import 'dart:math' as math;

import '../logic/billing.dart';
import '../models/models.dart';
import '../utils/month.dart';
import 'statement_parser.dart';

enum ImportStatus { ready, duplicate, ignored }

/// Um item da fatura já analisado contra os dados do app.
class ImportCandidate {
  final StatementItem item;
  final String key;
  final ImportStatus status;

  /// Mês de VENCIMENTO da fatura da parcela 1 (fatura atual - (parcela - 1)).
  final YearMonth firstCharge;
  bool selected;

  /// Plano de compra que parece ser este lançamento.
  final PurchasePlan? plan;

  /// Usar o lançamento como a compra do [plan] em vez de criar um gasto novo.
  bool linkToPlan;

  ImportCandidate({
    required this.item,
    required this.key,
    required this.status,
    required this.firstCharge,
    required this.selected,
    this.plan,
    this.linkToPlan = false,
  });

  bool get linksPlan => plan != null && linkToPlan;

  String get statusLabel => switch (status) {
        ImportStatus.duplicate => 'Já importado',
        ImportStatus.ignored => switch (item.kind) {
            ItemKind.payment => 'Pagamento (ignorado)',
            ItemKind.carriedBalance => 'Saldo anterior (ignorado)',
            _ => 'Ignorado',
          },
        ImportStatus.ready => switch (item.kind) {
            ItemKind.refund => 'Estorno',
            ItemKind.fee => 'Encargo',
            _ => 'Novo',
          },
      };
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

/// Prepara a importação: calcula chaves, detecta duplicados e o que vem marcado.
///
/// Parcelados usam como chave (cartão, descrição base, nº de parcelas, valor, 1º mês de cobrança),
/// então a parcela 10/10 da próxima fatura é reconhecida como parte da compra já importada.
List<ImportCandidate> analyzeStatement({
  required ParsedStatement statement,
  required YearMonth invoiceMonth,
  required String? cardId,
  required List<Expense> existing,
  List<PurchasePlan> plans = const [],
  List<CreditCard> cards = const [],
}) {
  final existingKeys = existing.map((e) => e.importKey).whereType<String>().toSet();
  final seen = <String, int>{};
  final out = <ImportCandidate>[];
  final usedPlans = <String>{};

  for (final item in statement.items) {
    final firstCharge = item.isInstallment ? invoiceMonth.add(-(item.installment! - 1)) : invoiceMonth;
    final cents = (item.amount * 100).round();
    final baseKey = item.isInstallment
        ? 'inst|${cardId ?? '-'}|${_norm(item.baseDescription)}|${item.installments}|$cents|${firstCharge.key}'
        : 'one|${cardId ?? '-'}|${_norm(item.description)}|${item.date.toIso8601String().substring(0, 10)}|$cents';
    // Lançamentos idênticos no mesmo arquivo recebem um índice para não serem fundidos.
    final n = seen.update(baseKey, (v) => v + 1, ifAbsent: () => 0);
    final key = n == 0 ? baseKey : '$baseKey#$n';

    final ImportStatus status;
    if (!item.importable || item.kind == ItemKind.carriedBalance) {
      status = ImportStatus.ignored;
    } else if (existingKeys.contains(key)) {
      status = ImportStatus.duplicate;
    } else {
      status = ImportStatus.ready;
    }

    final plan = status == ImportStatus.ready
        ? matchPlan(
            item: item,
            firstCharge: firstCharge,
            cardId: cardId,
            plans: plans.where((p) => !usedPlans.contains(p.id)),
            expenses: existing,
            cards: cards,
          )
        : null;
    if (plan != null) usedPlans.add(plan.id);

    out.add(ImportCandidate(
      item: item,
      key: key,
      status: status,
      firstCharge: firstCharge,
      selected: status == ImportStatus.ready && item.selectedByDefault,
      plan: plan,
      linkToPlan: plan != null,
    ));
  }
  return out;
}

/// Plano de compra que corresponde a um item da fatura, se houver.
///
/// - Plano já comprado (e ainda não vinculado a uma fatura): mesmo nº de parcelas, valor da parcela
///   parecido (2% ou R$ 1) e 1ª cobrança no mesmo mês (±1).
/// - Plano ainda não comprado: mesmo nº de parcelas, total parecido (5% ou R$ 5) e compra até 60 dias
///   da data prevista.
PurchasePlan? matchPlan({
  required StatementItem item,
  required YearMonth firstCharge,
  required String? cardId,
  required Iterable<PurchasePlan> plans,
  required List<Expense> expenses,
  List<CreditCard> cards = const [],
}) {
  if (item.kind != ItemKind.purchase || item.amount <= 0) return null;
  final n = item.installments ?? 1;
  for (final p in plans) {
    if (p.bought) {
      final e = expenses.where((x) => x.id == p.expenseId).firstOrNull;
      if (e == null || e.importKey != null || e.installments != n) continue;
      if (cardId != null && e.cardId != null && e.cardId != cardId) continue;
      if ((e.amount - item.amount).abs() > math.max(1.0, e.amount * 0.02)) continue;
      final card = cards.where((c) => c.id == e.cardId).firstOrNull;
      if (firstDueMonth(e, card).diff(firstCharge).abs() > 1) continue;
      return p;
    } else {
      if (p.installments != n) continue;
      final price = p.plannedPrice;
      if ((price - item.amount * n).abs() > math.max(5.0, price * 0.05)) continue;
      if (item.date.difference(p.date).inDays.abs() > 60) continue;
      return p;
    }
  }
  return null;
}

/// Converte os itens selecionados em gastos variáveis "Sem categoria".
List<Expense> buildExpenses({
  required List<ImportCandidate> candidates,
  required String? cardId,
  required String bank,
  required YearMonth invoiceMonth,
  required String Function() newId,
}) {
  return [
    for (final c in candidates)
      if (c.selected && c.status == ImportStatus.ready)
        expenseFromCandidate(c, cardId: cardId, bank: bank, invoiceMonth: invoiceMonth, newId: newId),
  ];
}

/// Gasto variável "Sem categoria" correspondente a um item da fatura.
Expense expenseFromCandidate(
  ImportCandidate c, {
  required String? cardId,
  required String bank,
  required YearMonth invoiceMonth,
  required String Function() newId,
}) {
  final it = c.item;
  return Expense(
    id: newId(),
    description: it.isInstallment ? it.baseDescription : it.description,
    group: ExpenseGroup.variable,
    categoryId: Expense.uncategorized,
    amount: it.amount,
    date: it.date,
    cardId: cardId,
    installments: it.isInstallment ? it.installments! : 1,
    chargeStart: c.firstCharge,
    importKey: c.key,
    notes: 'Importado da fatura $bank de ${invoiceMonth.shortLabel}',
  );
}

/// Sugere o mês da fatura: vencimento do documento, data do nome do arquivo ou próximo vencimento do cartão.
YearMonth guessInvoiceMonth(ParsedStatement s, {String? fileName, CreditCard? card, required YearMonth fallback}) {
  if (s.dueMonth != null) return s.dueMonth!;
  if (fileName != null) {
    final d = NubankCsvParser.dueDateFromFileName(fileName);
    if (d != null) return YearMonth.fromDate(d);
  }
  if (card != null && s.items.isNotEmpty) {
    final last = s.items.map((i) => i.date).reduce((a, b) => a.isAfter(b) ? a : b);
    return dueMonthOf(last, card);
  }
  return fallback;
}
