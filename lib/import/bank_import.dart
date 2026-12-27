import 'dart:math' as math;

import '../logic/agenda.dart';
import '../logic/finance.dart';
import '../models/models.dart';
import '../utils/month.dart';
import 'bank_statement.dart';
import 'importer.dart' show similarDescription;

enum BankStatus {
  /// Vira lançamento novo (gasto ou receita avulsa).
  ready,

  /// Parece uma conta, fatura, parcela ou receita cadastrada ainda em aberto. O usuário confirma.
  suggestion,

  /// Já está no app (lançado à mão ou conta já marcada como paga). Não vira outro lançamento.
  existing,

  /// Importado antes deste mesmo extrato.
  duplicate,

  /// Transferência para poupança ou aplicação, rendimento, Pix devolvido ou pagamento de fatura.
  ignored,
}

/// Um lançamento do extrato já analisado contra os dados do app.
class BankCandidate {
  final BankLine line;
  final String key;
  final BankStatus status;

  /// Por que ficou de fora ([BankStatus.ignored]).
  final String? reason;

  /// Conta, fatura, parcela ou receita do app que parece ser este lançamento.
  final DueItem? due;

  /// Gasto ou receita do app que já é este lançamento.
  final Expense? expense;
  final Income? income;

  /// Vira lançamento novo (em [BankStatus.ready], [BankStatus.existing] e [BankStatus.ignored]).
  bool selected;

  /// Em [BankStatus.suggestion]: null = sem decisão (não entra), true = é a conta do app (marca como
  /// paga/recebida), false = é outro lançamento (vira lançamento novo).
  bool? isDue;

  /// Categoria do gasto novo, escolhida na revisão. Null = "Sem categoria".
  Category? category;

  BankCandidate({
    required this.line,
    required this.key,
    required this.status,
    this.reason,
    this.due,
    this.expense,
    this.income,
    this.selected = false,
    this.isDue,
    this.category,
  });

  bool get isIncome => line.amount > 0;

  /// Pode ser marcado para virar lançamento novo.
  bool get selectable => status == BankStatus.ready || status == BankStatus.existing || status == BankStatus.ignored;

  /// Vai criar gasto ou receita.
  bool get creates => status == BankStatus.suggestion ? isDue == false : selectable && selected;

  /// Vai marcar a conta/receita do app como paga/recebida.
  bool get marksDue => status == BankStatus.suggestion && isDue == true;

  /// Gasto lançado à mão que vai só receber a chave do extrato (reimportar não duplica).
  bool get stamps => status == BankStatus.existing && expense != null && expense!.importKey == null && !selected;
}

String _norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

String _plain(String s) => s
    .toLowerCase()
    .replaceAll(RegExp('[áàâã]'), 'a')
    .replaceAll(RegExp('[éê]'), 'e')
    .replaceAll('í', 'i')
    .replaceAll(RegExp('[óôõ]'), 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ç', 'c');

/// Motivo para ignorar o lançamento por padrão, ou null.
String? _ignoreReason(BankLine l) {
  final t = _plain('${l.type} ${l.detail}');
  if (RegExp(r'fatura|cartao de credito').hasMatch(t) && l.amount < 0) return 'Pagamento de fatura';
  if (RegExp(r'remuneracao|rendimento').hasMatch(t)) return 'Rendimento';
  if (RegExp(r'poup|aplicacao|resgate|\bresg\b|tesouro|\bcdb\b').hasMatch(t)) return 'Poupança ou aplicação';
  return null;
}

bool _isRefund(BankLine l) => l.amount > 0 && _plain(l.type).contains('devolvid');

/// Diferença aceita para sugerir que o lançamento é uma conta do app: R$ 5 ou 15% do valor.
bool _close(double a, double b) => (a - b).abs() <= math.max(5.0, b.abs() * 0.15);

/// Analisa o extrato a partir do mês [from]: o que é novo, o que parece conta já cadastrada,
/// o que já está no app e o que fica de fora.
List<BankCandidate> analyzeBankStatement({
  required BankStatement statement,
  required YearMonth from,
  required FinanceCalculator calc,
}) {
  final data = calc.data;
  final lines = statement.lines;

  // Pix devolvido anula o Pix enviado do mesmo valor (até 7 dias antes).
  final refunded = <int>{};
  for (var i = 0; i < lines.length; i++) {
    if (!_isRefund(lines[i])) continue;
    for (var j = i - 1; j >= 0; j--) {
      final o = lines[j];
      if (lines[i].date.difference(o.date).inDays > 7) break;
      if (!refunded.contains(j) && o.amount < 0 && (o.amount + lines[i].amount).abs() < 0.005) {
        refunded
          ..add(i)
          ..add(j);
        break;
      }
    }
  }

  final byKey = {
    for (final e in data.expenses)
      if (e.importKey != null) e.importKey!: e,
  };
  final usedExpenses = Set<Expense>.identity();
  final usedIncomes = Set<Income>.identity();
  final usedDues = <(Object, String)>{};
  final duesByMonth = <YearMonth, List<DueItem>>{};
  List<DueItem> dues(YearMonth m) => duesByMonth.putIfAbsent(m, () => dueItems(calc, m));
  final seen = <String, int>{};
  final out = <BankCandidate>[];

  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final cents = (l.amount * 100).round();
    final baseKey =
        'bank|${_norm(statement.bank)}|${l.date.toIso8601String().substring(0, 10)}|$cents|${_norm(l.title)}';
    final n = seen.update(baseKey, (v) => v + 1, ifAbsent: () => 0);
    if (l.month < from) continue;
    final key = n == 0 ? baseKey : '$baseKey#$n';

    // Importado antes deste extrato.
    final dup = byKey[key];
    if (dup != null && usedExpenses.add(dup)) {
      out.add(BankCandidate(line: l, key: key, status: BankStatus.duplicate, expense: dup));
      continue;
    }
    if (l.amount > 0) {
      final inc = data.incomes
          .where(
            (x) =>
                !x.recurring &&
                !usedIncomes.contains(x) &&
                x.startMonth == l.month &&
                x.payDay == l.date.day &&
                (x.amount - l.amount).abs() < 0.005,
          )
          .firstOrNull;
      if (inc != null) {
        usedIncomes.add(inc);
        out.add(BankCandidate(line: l, key: key, status: BankStatus.duplicate, income: inc));
        continue;
      }
    }

    if (refunded.contains(i)) {
      out.add(BankCandidate(line: l, key: key, status: BankStatus.ignored, reason: 'Pix devolvido'));
      continue;
    }
    final reason = _ignoreReason(l) ?? (_isRefund(l) ? 'Devolução' : null);
    if (reason != null) {
      out.add(BankCandidate(line: l, key: key, status: BankStatus.ignored, reason: reason));
      continue;
    }

    // Conta, fatura, parcela ou receita cadastrada no mesmo mês.
    final value = l.amount.abs();
    final options = dues(l.month)
        .where((d) => d.isIncome == (l.amount > 0) && !usedDues.contains((d.source, d.month.key)));
    DueItem? best;
    for (final d in options) {
      if (!_close(value, d.amount)) continue;
      if (d.paid && (d.amount - value).abs() >= 0.005) continue; // paga com outro valor: é outro lançamento
      if (best == null) {
        best = d;
        continue;
      }
      final diff = (d.amount - value).abs(), bestDiff = (best.amount - value).abs();
      if (diff < bestDiff - 0.004 ||
          ((diff - bestDiff).abs() < 0.005 &&
              d.date.difference(l.date).inDays.abs() < best.date.difference(l.date).inDays.abs())) {
        best = d;
      }
    }
    if (best != null) {
      usedDues.add((best.source, best.month.key));
      final exact = (best.amount - value).abs() < 0.005;
      out.add(
        best.paid
            ? BankCandidate(line: l, key: key, status: BankStatus.existing, due: best)
            : BankCandidate(
                line: l,
                key: key,
                status: BankStatus.suggestion,
                due: best,
                // Receita com o valor exato já vem confirmada; contas o usuário confirma.
                isDue: best.isIncome && exact ? true : null,
              ),
      );
      continue;
    }

    // Gasto lançado à mão (sem cartão, mesmo valor, até 3 dias): primeiro com descrição parecida.
    if (l.amount < 0) {
      Expense? match;
      for (final strict in [true, false]) {
        var bestDays = 4;
        for (final e in data.expenses) {
          if (usedExpenses.contains(e) || e.recurring || e.cardId != null || e.installments > 1) continue;
          if (e.importKey != null && e.importKey!.startsWith('bank|')) continue;
          if ((e.amount - value).abs() >= 0.005) continue;
          final days = e.date.difference(l.date).inDays.abs();
          if (days >= bestDays) continue;
          if (strict && !similarDescription(e.description, l.title)) continue;
          match = e;
          bestDays = days;
        }
        if (match != null) break;
      }
      if (match != null) {
        usedExpenses.add(match);
        out.add(BankCandidate(line: l, key: key, status: BankStatus.existing, expense: match));
        continue;
      }
    }

    out.add(BankCandidate(line: l, key: key, status: BankStatus.ready, selected: true));
  }
  return out;
}

/// Gasto variável "Sem categoria" de uma saída do extrato.
Expense expenseFromLine(BankCandidate c, {required String bank, required String Function() newId}) => Expense(
  id: newId(),
  description: c.line.title,
  group: c.category?.group ?? ExpenseGroup.variable,
  categoryId: c.category?.id ?? Expense.uncategorized,
  amount: -c.line.amount,
  date: c.line.date,
  importKey: c.key,
  notes: 'Importado do extrato $bank (${c.line.type})',
);

/// Receita avulsa, já recebida, de uma entrada do extrato.
Income incomeFromLine(BankCandidate c, {required String Function() newId}) => Income(
  id: newId(),
  description: c.line.title,
  amount: c.line.amount,
  startMonth: c.line.month,
  recurring: false,
  payDay: c.line.date.day,
  receivedMonths: {c.line.month.key},
);
