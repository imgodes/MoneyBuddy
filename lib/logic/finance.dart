import 'dart:math' as math;

import '../models/models.dart';
import '../utils/month.dart';
import 'billing.dart';

/// Taxa mensal equivalente a uma taxa anual composta.
double monthlyRate(double annualRate) => math.pow(1 + annualRate, 1 / 12).toDouble() - 1;

/// Evolução mês a mês de um investimento com aportes mensais constantes.
/// Retorna [months]+1 pontos (o índice 0 é o valor inicial).
/// Convenção: o rendimento do mês incide sobre o saldo anterior e o aporte entra no fim do mês.
List<double> compoundSeries({
  required double initial,
  required double monthlyContribution,
  required double annualRate,
  required int months,
}) {
  final r = monthlyRate(annualRate);
  final out = <double>[initial];
  var v = initial;
  for (var i = 0; i < months; i++) {
    v = v * (1 + r) + monthlyContribution;
    out.add(v);
  }
  return out;
}

double futureValue({
  required double initial,
  required double monthlyContribution,
  required double annualRate,
  required int months,
}) =>
    compoundSeries(
      initial: initial,
      monthlyContribution: monthlyContribution,
      annualRate: annualRate,
      months: months,
    ).last;

/// Desempenho de um investimento até um mês de referência.
class InvestmentPerformance {
  final double currentValue;
  final double invested;

  /// Se o valor atual veio de um saldo informado (true) ou de estimativa (false).
  final bool fromStatement;
  final YearMonth? lastStatementMonth;

  /// Rendimento do último mês com saldo informado consecutivo (null se não há dados).
  final double? lastMonthYield;
  final double? lastMonthYieldPct;

  const InvestmentPerformance({
    required this.currentValue,
    required this.invested,
    required this.fromStatement,
    this.lastStatementMonth,
    this.lastMonthYield,
    this.lastMonthYieldPct,
  });

  double get gain => currentValue - invested;
  double get gainPct => invested > 0 ? gain / invested : 0;
}

double contributionsUntil(Investment inv, YearMonth ym) => inv.contributions.entries
    .where((e) => YearMonth.parse(e.key) <= ym)
    .fold(0.0, (s, e) => s + e.value);

InvestmentPerformance performanceOf(Investment inv, YearMonth ref) {
  final invested = inv.initialAmount + contributionsUntil(inv, ref);

  final statementMonths = inv.balances.keys.map(YearMonth.parse).where((m) => m <= ref).toList()..sort();

  if (statementMonths.isEmpty) {
    // Estima: compõe o valor inicial e cada aporte pela taxa esperada.
    final r = monthlyRate(inv.expectedAnnualRate);
    var v = inv.initialAmount;
    for (var m = inv.startMonth.add(1); m <= ref; m = m.add(1)) {
      v = v * (1 + r) + (inv.contributions[m.key] ?? 0);
    }
    // Aporte do mês inicial (se houver) rende desde então.
    final startContribution = inv.contributions[inv.startMonth.key] ?? 0;
    v += startContribution * math.pow(1 + r, ref.diff(inv.startMonth)).toDouble();
    return InvestmentPerformance(currentValue: v, invested: invested, fromStatement: false);
  }

  final last = statementMonths.last;
  var value = inv.balances[last.key]!;
  // Aportes registrados depois do último extrato somam ao valor.
  for (var m = last.add(1); m <= ref; m = m.add(1)) {
    value += inv.contributions[m.key] ?? 0;
  }

  double? y, yPct;
  final prev = last.add(-1);
  final prevBalance = inv.balances[prev.key] ?? (prev == inv.startMonth.add(-1) ? inv.initialAmount : null);
  if (prevBalance != null) {
    y = inv.balances[last.key]! - prevBalance - (inv.contributions[last.key] ?? 0);
    yPct = prevBalance > 0 ? y / prevBalance : null;
  }

  return InvestmentPerformance(
    currentValue: value,
    invested: invested,
    fromStatement: true,
    lastStatementMonth: last,
    lastMonthYield: y,
    lastMonthYieldPct: yPct,
  );
}

/// Linha de categoria no "Orçado x Real".
class CategoryLine {
  final Category category;
  final double budget;
  final List<Occurrence> occurrences;

  CategoryLine(this.category, this.budget, this.occurrences);

  double get actual => occurrences.fold(0.0, (s, o) => s + o.amount);

  /// Para projeção: o maior entre o orçado e o já comprometido.
  double get expected => math.max(budget, actual);
}

class GroupSummary {
  final ExpenseGroup group;
  final List<CategoryLine> lines;

  /// Ocorrências cuja categoria foi apagada.
  final List<Occurrence> orphans;

  GroupSummary(this.group, this.lines, this.orphans);

  double get budget => lines.fold(0.0, (s, l) => s + l.budget);
  double get actual => lines.fold(0.0, (s, l) => s + l.actual) + orphans.fold(0.0, (s, o) => s + o.amount);
  double get expected => lines.fold(0.0, (s, l) => s + l.expected) + orphans.fold(0.0, (s, o) => s + o.amount);
}

class MonthSummary {
  final YearMonth month;
  final double income;
  final GroupSummary fixed;
  final GroupSummary variable;
  final double debtPlanned;
  final double debtActual;
  final double investPlanned;
  final double investActual;

  MonthSummary({
    required this.month,
    required this.income,
    required this.fixed,
    required this.variable,
    required this.debtPlanned,
    required this.debtActual,
    required this.investPlanned,
    required this.investActual,
  });

  double get expensesBudget => fixed.budget + variable.budget;
  double get expensesActual => fixed.actual + variable.actual;

  double get totalPlanned => fixed.budget + variable.budget + debtPlanned + investPlanned;
  double get totalActual => fixed.actual + variable.actual + debtActual + investActual;

  /// Saída esperada: maior entre orçado e real por categoria + dívidas + aportes planejados.
  double get totalExpected => fixed.expected + variable.expected + debtPlanned + math.max(investPlanned, investActual);

  double get balancePlanned => income - totalPlanned;
  double get balanceActual => income - totalActual;
  double get balanceExpected => income - totalExpected;
}

class FinanceCalculator {
  final AppData data;
  late final Map<String, CreditCard> _cards = {for (final c in data.cards) c.id: c};

  FinanceCalculator(this.data);

  CreditCard? cardOf(Expense e) => e.cardId == null ? null : _cards[e.cardId];

  List<Occurrence> occurrences(YearMonth ym, {ExpenseGroup? group}) {
    final out = <Occurrence>[];
    for (final e in data.expenses) {
      if (group != null && e.group != group) continue;
      final o = occurrenceIn(e, ym, cardOf(e));
      if (o != null) out.add(o);
    }
    return out;
  }

  GroupSummary group(YearMonth ym, ExpenseGroup g) {
    final occ = occurrences(ym, group: g);
    final cats = data.categories.where((c) => c.group == g).toList();
    final ids = cats.map((c) => c.id).toSet();
    final lines = [
      for (final c in cats) CategoryLine(c, c.budgetFor(ym), occ.where((o) => o.expense.categoryId == c.id).toList()),
    ];
    final orphans = occ.where((o) => !ids.contains(o.expense.categoryId)).toList();
    return GroupSummary(g, lines, orphans);
  }

  double income(YearMonth ym) => data.incomes.fold(0.0, (s, i) => s + i.amountFor(ym));

  double debtPlanned(YearMonth ym) => data.debts.fold(0.0, (s, d) => s + d.plannedFor(ym));
  double debtActual(YearMonth ym) => data.debts.fold(0.0, (s, d) => s + d.actualFor(ym));

  double investPlanned(YearMonth ym) => data.investments
      .where((i) => i.startMonth <= ym)
      .fold(0.0, (s, i) => s + i.plannedMonthlyContribution);

  double investActual(YearMonth ym) => data.investments.fold(0.0, (s, i) => s + (i.contributions[ym.key] ?? 0));

  MonthSummary month(YearMonth ym) => MonthSummary(
        month: ym,
        income: income(ym),
        fixed: group(ym, ExpenseGroup.fixed),
        variable: group(ym, ExpenseGroup.variable),
        debtPlanned: debtPlanned(ym),
        debtActual: debtActual(ym),
        investPlanned: investPlanned(ym),
        investActual: investActual(ym),
      );

  /// Saldo da conta no início de [ym]: o último saldo informado até [ym] somado ao resultado
  /// real (receitas − saídas) de cada mês desde então. Null se nunca foi informado.
  double? openingBalance(YearMonth ym) {
    final informed = data.openingBalances.keys.map(YearMonth.parse).where((m) => m <= ym).toList()..sort();
    if (informed.isEmpty) return null;
    var m = informed.last;
    var value = data.openingBalances[m.key]!;
    while (m < ym) {
      value += month(m).balanceActual;
      m = m.add(1);
    }
    return value;
  }

  /// Total de cada fatura de cartão que vence em [ym].
  Map<CreditCard, double> cardInvoices(YearMonth ym) {
    final out = <CreditCard, double>{};
    for (final o in occurrences(ym)) {
      final c = cardOf(o.expense);
      if (c == null) continue;
      out[c] = (out[c] ?? 0) + o.amount;
    }
    return out;
  }

  double portfolioValue(YearMonth ref) =>
      data.investments.fold(0.0, (s, i) => s + performanceOf(i, ref).currentValue);

  double portfolioInvested(YearMonth ref) =>
      data.investments.fold(0.0, (s, i) => s + performanceOf(i, ref).invested);

  /// Projeção mês a mês a partir de [from] por [months] meses.
  List<ProjectionRow> projection(YearMonth from, int months) {
    final rows = <ProjectionRow>[];
    var cash = data.settings.currentCash;
    final invValues = {for (final i in data.investments) i.id: performanceOf(i, from.add(-1)).currentValue};

    for (var k = 0; k < months; k++) {
      final ym = from.add(k);
      final s = month(ym);
      // Mês atual: usa o que já foi lançado/pago se maior que o orçado.
      final contrib = math.max(s.investPlanned, s.investActual);
      final outflow = s.fixed.expected + s.variable.expected + s.debtPlanned + contrib;
      final net = s.income - outflow;
      cash += net;

      var invTotal = 0.0;
      for (final inv in data.investments) {
        if (ym < inv.startMonth) {
          invTotal += invValues[inv.id]!;
          continue;
        }
        final c = math.max(inv.plannedMonthlyContribution, inv.contributions[ym.key] ?? 0);
        final v = invValues[inv.id]! * (1 + monthlyRate(inv.expectedAnnualRate)) + c;
        invValues[inv.id] = v;
        invTotal += v;
      }

      rows.add(ProjectionRow(
        month: ym,
        income: s.income,
        fixed: s.fixed.expected,
        variable: s.variable.expected,
        debts: s.debtPlanned,
        investments: contrib,
        net: net,
        cash: cash,
        invested: invTotal,
      ));
    }
    return rows;
  }

  /// Eventos que liberam caixa: dívidas e parcelamentos que terminam no período.
  List<ProjectionEvent> endingEvents(YearMonth from, int months) {
    final to = from.add(months - 1);
    final out = <ProjectionEvent>[];
    for (final d in data.debts) {
      if (d.lastMonth >= from && d.lastMonth <= to) {
        out.add(ProjectionEvent(d.lastMonth, 'Dívida quitada: ${d.name}', d.monthlyPayment));
      }
    }
    for (final e in data.expenses) {
      final last = lastChargeMonth(e, cardOf(e));
      if (last == null) continue;
      if ((e.installments > 1 || e.recurring) && last >= from && last <= to) {
        out.add(ProjectionEvent(last, 'Última parcela: ${e.description}', e.amount));
      }
    }
    out.sort((a, b) => a.month.compareTo(b.month));
    return out;
  }
}

class ProjectionRow {
  final YearMonth month;
  final double income, fixed, variable, debts, investments, net, cash, invested;

  ProjectionRow({
    required this.month,
    required this.income,
    required this.fixed,
    required this.variable,
    required this.debts,
    required this.investments,
    required this.net,
    required this.cash,
    required this.invested,
  });

  double get outflow => fixed + variable + debts + investments;
  double get netWorth => cash + invested;
}

class ProjectionEvent {
  final YearMonth month;
  final String label;

  /// Valor mensal que deixa de sair a partir do mês seguinte.
  final double monthlyRelief;

  ProjectionEvent(this.month, this.label, this.monthlyRelief);
}

/// Valor presente de uma renda mensal [pmt] por [months] meses (anuidade).
double presentValueAnnuity(double pmt, double annualRate, int months) {
  if (months <= 0) return 0;
  final r = monthlyRate(annualRate);
  if (r.abs() < 1e-12) return pmt * months;
  return pmt * (1 - math.pow(1 + r, -months)) / r;
}

/// Aporte mensal necessário para sair de [initial] e chegar em [target] em [months] meses.
double requiredMonthlyContribution({
  required double target,
  required double initial,
  required double annualRate,
  required int months,
}) {
  if (months <= 0) return math.max(0, target - initial);
  final r = monthlyRate(annualRate);
  final growth = math.pow(1 + r, months).toDouble();
  final gap = target - initial * growth;
  if (gap <= 0) return 0;
  if (r.abs() < 1e-12) return gap / months;
  return gap * r / (growth - 1);
}

/// Taxa real (descontada a inflação) a partir de uma taxa nominal.
double realRate(double nominal, double inflation) => (1 + nominal) / (1 + inflation) - 1;
