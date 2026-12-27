import 'dart:math' as math;

import '../logic/billing.dart';
import '../models/models.dart';
import '../utils/month.dart';
import 'statement_parser.dart';

enum ImportStatus {
  ready,
  duplicate,

  /// Parece um lançamento que já está no app (mesmo cartão, valor, data e fatura), mas não veio
  /// deste mesmo arquivo: por exemplo, lançado à mão ou importado da fatura aberta/PDF.
  /// Por padrão não vira gasto novo; o gasto existente só recebe os dados da fatura.
  existing,
  ignored,
}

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

  /// Gasto do app que corresponde a este item ([ImportStatus.duplicate] ou [ImportStatus.existing]).
  final Expense? match;

  /// Categoria do gasto novo, escolhida na revisão (começa na sugestão do histórico). Null = "Sem categoria".
  Category? category;

  ImportCandidate({
    required this.item,
    required this.key,
    required this.status,
    required this.firstCharge,
    required this.selected,
    this.plan,
    this.linkToPlan = false,
    this.match,
    this.category,
  });

  /// Como o gasto vai se chamar no app.
  String get description => item.isInstallment ? item.baseDescription : item.description;

  bool get linksPlan => plan != null && linkToPlan;

  /// Pode ser marcado para virar gasto novo.
  bool get selectable => status == ImportStatus.ready || status == ImportStatus.existing;

  /// Vai só completar o gasto que já existe (sem criar outro).
  bool get merges => status == ImportStatus.existing && !selected;

  String get statusLabel => switch (status) {
        ImportStatus.duplicate => 'Já importado',
        ImportStatus.existing => selected ? 'Novo (mesmo assim)' : 'Já lançado',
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

/// Descrições parecidas? Os bancos escrevem o mesmo lugar de jeitos diferentes
/// ("DL *UberRides" na fatura fechada, "DL *UberRidesSao PauloBRA" na planilha, "Uber" à mão).
bool similarDescription(String a, String b) {
  final x = _norm(a).replaceAll(' ', ''), y = _norm(b).replaceAll(' ', '');
  if (x.isEmpty || y.isEmpty) return false;
  if (x.startsWith(y) || y.startsWith(x)) return true;
  var common = 0;
  while (common < x.length && common < y.length && x[common] == y[common]) {
    common++;
  }
  if (common >= 6) return true;
  bool tokenIn(String words, String other) => _norm(words).split(' ').any((w) => w.length >= 4 && other.contains(w));
  return tokenIn(a, y) || tokenIn(b, x);
}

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
  final byKey = {for (final e in existing) if (e.importKey != null) e.importKey!: e};
  final seen = <String, int>{};
  final out = <ImportCandidate>[];
  final usedPlans = <String>{};
  final used = Set<Expense>.identity();
  final card = cards.where((c) => c.id == cardId).firstOrNull;

  for (final item in statement.items) {
    final firstCharge = item.isInstallment ? invoiceMonth.add(-(item.installment! - 1)) : invoiceMonth;
    final cents = (item.amount * 100).round();
    final baseKey = item.isInstallment
        ? 'inst|${cardId ?? '-'}|${_norm(item.baseDescription)}|${item.installments}|$cents|${firstCharge.key}'
        : 'one|${cardId ?? '-'}|${_norm(item.description)}|${item.date.toIso8601String().substring(0, 10)}|$cents';
    // Lançamentos idênticos no mesmo arquivo recebem um índice para não serem fundidos.
    final n = seen.update(baseKey, (v) => v + 1, ifAbsent: () => 0);
    final key = n == 0 ? baseKey : '$baseKey#$n';

    ImportStatus status;
    Expense? match;
    if (!item.importable || item.kind == ItemKind.carriedBalance) {
      status = ImportStatus.ignored;
    } else if (byKey[key] != null && !used.contains(byKey[key])) {
      status = ImportStatus.duplicate;
      match = byKey[key];
      used.add(match!);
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
      match: match,
    ));
  }

  // Mescla com o que já existe: primeiro com descrição parecida, depois só por valor/data/fatura.
  for (final strict in [true, false]) {
    for (var i = 0; i < out.length; i++) {
      final c = out[i];
      if (c.status != ImportStatus.ready || c.plan != null) continue;
      final m = _findExisting(c, existing, used, cardId: cardId, card: card, strict: strict);
      if (m == null) continue;
      used.add(m);
      out[i] = ImportCandidate(
        item: c.item,
        key: c.key,
        status: ImportStatus.existing,
        firstCharge: c.firstCharge,
        selected: false,
        match: m,
      );
    }
  }
  return out;
}

/// Gasto do app que parece ser o item [c]: mesmo cartão, mesmo valor (centavos), mesmo nº de parcelas,
/// mesma fatura (±1 mês, para tolerar fechamento mal configurado) e, se à vista, data a até 3 dias.
Expense? _findExisting(
  ImportCandidate c,
  List<Expense> existing,
  Set<Expense> used, {
  required String? cardId,
  required CreditCard? card,
  required bool strict,
}) {
  final it = c.item;
  Expense? best;
  var bestDays = 1 << 30;
  for (final e in existing) {
    if (used.contains(e) || e.recurring || e.cardId != cardId) continue;
    if ((e.amount - it.amount).abs() > 0.005) continue;
    if (it.isInstallment ? e.installments != it.installments : e.installments > 1) continue;
    if (firstDueMonth(e, card).diff(c.firstCharge).abs() > 1) continue;
    final days = e.date.difference(it.date).inDays.abs();
    if (!it.isInstallment && days > 3) continue;
    if (strict && !similarDescription(e.description, it.isInstallment ? it.baseDescription : it.description)) continue;
    if (days < bestDays) {
      best = e;
      bestDays = days;
    }
  }
  return best;
}

/// Gastos importados antes para esta fatura (mesmo cartão e mês de vencimento) que não aparecem
/// no arquivo: compras canceladas, ou que vieram de outro formato (ex.: IOF por compra na planilha
/// e somado no PDF). Ficam para o usuário decidir se exclui.
List<Expense> missingFromStatement({
  required List<ImportCandidate> candidates,
  required List<Expense> existing,
  required YearMonth invoiceMonth,
  required String? cardId,
  List<CreditCard> cards = const [],
}) {
  final card = cards.where((c) => c.id == cardId).firstOrNull;
  final matched = Set<Expense>.identity()..addAll([for (final c in candidates) if (c.match != null) c.match!]);
  return [
    for (final e in existing)
      if (e.importKey != null &&
          !e.recurring &&
          e.cardId == cardId &&
          !matched.contains(e) &&
          _dueIn(e, card, invoiceMonth))
        e,
  ];
}

bool _dueIn(Expense e, CreditCard? card, YearMonth ym) {
  final first = firstDueMonth(e, card);
  return ym >= first && ym.diff(first) < e.installments;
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
      if (c.selected && c.selectable)
        expenseFromCandidate(c, cardId: cardId, bank: bank, invoiceMonth: invoiceMonth, newId: newId),
  ];
}

/// Gasto correspondente a um item da fatura, na categoria escolhida na revisão (ou "Sem categoria").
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
    description: c.description,
    group: c.category?.group ?? ExpenseGroup.variable,
    categoryId: c.category?.id ?? Expense.uncategorized,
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
