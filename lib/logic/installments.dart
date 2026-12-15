import '../models/models.dart';
import '../utils/month.dart';
import 'billing.dart';
import 'finance.dart';

/// Origem de uma parcela: compra parcelada (cartão ou não) ou dívida.
enum InstallmentKind { purchase, debt }

/// Uma parcela que cai em um mês.
class ActiveInstallment {
  /// Id do gasto ou da dívida.
  final String id;
  final String name;

  /// Cartão, categoria ou credor.
  final String detail;
  final InstallmentKind kind;

  /// Valor da parcela no mês.
  final double amount;

  /// Número da parcela no mês (1..total).
  final int current;
  final int total;
  final YearMonth lastMonth;

  /// Quanto ainda falta pagar depois deste mês.
  final double remainingAmount;

  const ActiveInstallment({
    required this.id,
    required this.name,
    required this.detail,
    required this.kind,
    required this.amount,
    required this.current,
    required this.total,
    required this.lastMonth,
    required this.remainingAmount,
  });

  /// Parcelas que ainda faltam depois deste mês.
  int get remaining => total - current;
  double get progress => total > 0 ? current / total : 1;
}

/// Parcelas de um mês e o peso delas no orçamento.
class InstallmentSummary {
  final YearMonth month;

  /// Ordenadas pelo mês em que acabam (e pelo valor, da maior para a menor).
  final List<ActiveInstallment> items;
  final double income;

  /// Saídas previstas do mês (gastos, dívidas e investimentos).
  final double outflow;

  const InstallmentSummary(this.month, this.items, this.income, this.outflow);

  int get count => items.length;
  double get total => items.fold(0.0, (s, i) => s + i.amount);
  double get purchases => items.where((i) => i.kind == InstallmentKind.purchase).fold(0.0, (s, i) => s + i.amount);
  double get debts => items.where((i) => i.kind == InstallmentKind.debt).fold(0.0, (s, i) => s + i.amount);
  double get remainingAmount => items.fold(0.0, (s, i) => s + i.remainingAmount);

  /// Fração da renda do mês comprometida com parcelas.
  double get ofIncome => income > 0 ? total / income : 0;

  /// Fração das saídas previstas do mês que são parcelas.
  double get ofOutflow => outflow > 0 ? total / outflow : 0;

  /// Último mês com alguma parcela (null se não há parcelas).
  YearMonth? get lastMonth => items.isEmpty ? null : items.map((i) => i.lastMonth).reduce((a, b) => a > b ? a : b);
}

/// Total de parcelas de um mês, separado por origem.
class InstallmentMonth {
  final YearMonth month;
  final double purchases, debts;
  const InstallmentMonth(this.month, this.purchases, this.debts);
  double get total => purchases + debts;
}

bool _isInstallment(Expense e) => !e.recurring && e.installments > 1;

extension InstallmentMath on FinanceCalculator {
  /// Parcelas (compras parceladas e dívidas) que caem em [ym].
  List<ActiveInstallment> installmentsIn(YearMonth ym) {
    final out = <ActiveInstallment>[];
    final cats = {for (final c in data.categories) c.id: c.name};
    for (final e in data.expenses) {
      if (!_isInstallment(e)) continue;
      final card = cardOf(e);
      final o = occurrenceIn(e, ym, card);
      if (o == null) continue;
      final last = lastChargeMonth(e, card)!;
      var rest = 0.0;
      for (var m = ym.add(1); m <= last; m = m.add(1)) {
        rest += e.overrides[m.key] ?? e.amount;
      }
      out.add(
        ActiveInstallment(
          id: e.id,
          name: e.description,
          detail: card?.name ?? cats[e.categoryId] ?? 'Sem categoria',
          kind: InstallmentKind.purchase,
          amount: o.amount,
          current: o.installment!,
          total: e.installments,
          lastMonth: last,
          remainingAmount: rest,
        ),
      );
    }
    for (final d in data.debts) {
      final n = d.installmentAt(ym);
      if (n == null) continue;
      out.add(
        ActiveInstallment(
          id: d.id,
          name: d.name,
          detail: d.creditor.isEmpty ? 'Dívida' : d.creditor,
          kind: InstallmentKind.debt,
          amount: d.actualFor(ym),
          current: n,
          total: d.totalInstallments,
          lastMonth: d.lastMonth,
          remainingAmount: d.monthlyPayment * (d.totalInstallments - n),
        ),
      );
    }
    out.sort((a, b) {
      final c = a.lastMonth.compareTo(b.lastMonth);
      return c != 0 ? c : b.amount.compareTo(a.amount);
    });
    return out;
  }

  InstallmentSummary installmentSummary(YearMonth ym) {
    final m = month(ym);
    return InstallmentSummary(ym, installmentsIn(ym), m.income, m.totalExpected);
  }

  /// Quanto as parcelas já contratadas pesam em cada mês a partir de [from].
  List<InstallmentMonth> installmentTimeline(YearMonth from, int months) => [
    for (var k = 0; k < months; k++)
      () {
        final ym = from.add(k);
        var purchases = 0.0;
        for (final e in data.expenses) {
          if (!_isInstallment(e)) continue;
          purchases += occurrenceIn(e, ym, cardOf(e))?.amount ?? 0;
        }
        final debts = data.debts.fold(0.0, (s, d) => s + d.actualFor(ym));
        return InstallmentMonth(ym, purchases, debts);
      }(),
  ];
}
