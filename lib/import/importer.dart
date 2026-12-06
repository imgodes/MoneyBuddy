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

  /// Mês de cobrança da parcela 1 (fatura atual - (parcela - 1)).
  final YearMonth firstCharge;
  bool selected;

  ImportCandidate({
    required this.item,
    required this.key,
    required this.status,
    required this.firstCharge,
    required this.selected,
  });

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
}) {
  final existingKeys = existing.map((e) => e.importKey).whereType<String>().toSet();
  final seen = <String, int>{};
  final out = <ImportCandidate>[];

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

    out.add(ImportCandidate(
      item: item,
      key: key,
      status: status,
      firstCharge: firstCharge,
      selected: status == ImportStatus.ready && item.selectedByDefault,
    ));
  }
  return out;
}

/// Converte os itens selecionados em gastos variáveis "Sem categoria".
List<Expense> buildExpenses({
  required List<ImportCandidate> candidates,
  required String? cardId,
  required String bank,
  required YearMonth invoiceMonth,
  required String Function() newId,
}) {
  final out = <Expense>[];
  for (final c in candidates) {
    if (!c.selected || c.status != ImportStatus.ready) continue;
    final it = c.item;
    out.add(Expense(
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
    ));
  }
  return out;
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
    return chargeMonth(last, card);
  }
  return fallback;
}
