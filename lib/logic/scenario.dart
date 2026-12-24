import 'dart:math' as math;

import '../models/models.dart';
import '../utils/month.dart';
import 'billing.dart';
import 'finance.dart';
import 'financing.dart';
import 'installments.dart';

/// Simulador "e se...?": ajustes aplicados sobre uma CÓPIA dos dados, para comparar
/// a projeção atual com a do cenário. Nada aqui altera os dados reais.

/// Categoria sem orçamento onde entram os gastos criados pela simulação, para que
/// eles sempre somem (e não fiquem "escondidos" dentro do orçamento de outra categoria).
const scenarioCategoryId = '__simulacao__';

sealed class Adjustment {
  final String id;
  bool enabled;
  Adjustment(this.id, {this.enabled = true});

  String get title;

  /// Mês a partir do qual o ajuste vale.
  YearMonth get from;

  /// Aplica o ajuste em [d] (cópia). [base] calcula sobre os dados originais.
  void applyTo(AppData d, FinanceCalculator base);
}

/// Aumento (ou redução) de salário a partir de um mês.
class IncomeChange extends Adjustment {
  double value;

  /// true: [value] é uma fração da renda do mês (0.1 = 10%); false: valor em reais.
  bool percent;
  @override
  YearMonth from;

  IncomeChange(super.id, {required this.value, required this.from, this.percent = false, super.enabled});

  double monthlyAmount(FinanceCalculator base) => percent ? base.income(from) * value : value;

  @override
  String get title => value >= 0 ? 'Aumento de salário' : 'Redução de salário';

  @override
  void applyTo(AppData d, FinanceCalculator base) {
    final v = monthlyAmount(base);
    if (v == 0) return;
    d.incomes.add(Income(id: 'sim-$id', description: title, amount: v, startMonth: from));
  }
}

/// Receita que entra uma vez só, em [date]: 13º, PLR, venda de um bem.
class ExtraIncome extends Adjustment {
  String description;
  double amount;
  DateTime date;

  ExtraIncome(super.id, {required this.description, required this.amount, required this.date, super.enabled});

  @override
  YearMonth get from => YearMonth.fromDate(date);

  @override
  String get title => description.isEmpty ? 'Receita extra' : description;

  @override
  void applyTo(AppData d, FinanceCalculator base) {
    if (amount <= 0) return;
    d.incomes.add(
      Income(id: 'sim-$id', description: title, amount: amount, startMonth: from, recurring: false, payDay: date.day),
    );
  }
}

/// Nova compra parcelada: [amount] por parcela, [count] vezes, a partir de [from].
class NewInstallment extends Adjustment {
  String description;
  double amount;
  int count;
  @override
  YearMonth from;

  NewInstallment(
    super.id, {
    required this.description,
    required this.amount,
    required this.count,
    required this.from,
    super.enabled,
  });

  double get total => amount * count;
  YearMonth get lastMonth => from.add(count - 1);

  @override
  String get title => description.isEmpty ? 'Nova parcela' : description;

  @override
  void applyTo(AppData d, FinanceCalculator base) {
    if (amount <= 0 || count <= 0) return;
    d.expenses.add(
      Expense(
        id: 'sim-$id',
        description: title,
        group: ExpenseGroup.variable,
        categoryId: scenarioCategoryId,
        amount: amount,
        date: from.firstDay,
        installments: count,
        chargeStart: from,
      ),
    );
  }
}

/// Aporte extra por mês em um investimento a partir de [from].
class ExtraInvestment extends Adjustment {
  double amount;
  double annualRate;
  @override
  YearMonth from;

  ExtraInvestment(super.id, {required this.amount, required this.from, this.annualRate = 0.10, super.enabled});

  @override
  String get title => 'Investir mais por mês';

  @override
  void applyTo(AppData d, FinanceCalculator base) {
    if (amount == 0) return;
    d.investments.add(
      Investment(
        id: 'sim-$id',
        name: title,
        type: 'Simulação',
        expectedAnnualRate: annualRate,
        plannedMonthlyContribution: amount,
        startMonth: from,
      ),
    );
  }
}

/// Adiantar parcelas de uma compra parcelada ou dívida.
///
/// No mês [from] paga-se a parcela normal do mês e, além dela, as [count] ÚLTIMAS
/// parcelas, cada uma pelo valor com desconto [parcelValue]. Essas parcelas deixam de
/// ser cobradas no fim do parcelamento.
class Prepayment extends Adjustment {
  final String targetId;
  final bool isDebt;

  /// Nome da compra/dívida (para exibir mesmo que ela seja apagada depois).
  final String targetName;
  int count;
  double parcelValue;
  @override
  YearMonth from;

  Prepayment(
    super.id, {
    required this.targetId,
    required this.isDebt,
    required this.targetName,
    required this.count,
    required this.parcelValue,
    required this.from,
    super.enabled,
  });

  double get total => parcelValue * count;

  @override
  String get title => 'Adiantar $targetName';

  @override
  void applyTo(AppData d, FinanceCalculator base) {
    if (count <= 0) return;
    if (isDebt) {
      final debt = d.debts.where((x) => x.id == targetId).firstOrNull;
      // Financiamento não adianta parcela: amortiza (veja [Amortization]).
      if (debt == null || debt.financing != null) return;
      final n = math.min(count, debt.lastMonth.diff(from));
      if (n <= 0) return;
      debt.totalInstallments -= n;
      _payment(d, n);
    } else {
      final e = d.expenses.where((x) => x.id == targetId).firstOrNull;
      if (e == null) return;
      final last = lastChargeMonth(e, base.cardOf(e));
      if (last == null) return;
      final n = math.min(count, last.diff(from));
      if (n <= 0) return;
      // A parcela fazia parte do orçamento da categoria: o orçamento desses meses cai junto,
      // senão o alívio ficaria escondido quando o orçado é maior que o lançado.
      final cat = d.categories.where((c) => c.id == e.categoryId && c.id != PurchasePlan.categoryId).firstOrNull;
      if (cat != null) {
        for (var m = last.add(1 - n); m <= last; m = m.add(1)) {
          cat.budgetOverrides[m.key] = math.max(0, cat.budgetFor(m) - (e.overrides[m.key] ?? e.amount));
        }
      }
      e.installments -= n;
      _payment(d, n);
    }
  }

  void _payment(AppData d, int n) {
    d.expenses.add(
      Expense(
        id: 'sim-$id',
        description: title,
        group: ExpenseGroup.variable,
        categoryId: scenarioCategoryId,
        amount: parcelValue * n,
        date: from.firstDay,
        chargeStart: from,
      ),
    );
  }
}

/// Usar um dinheiro extra num financiamento: amortizar o saldo devedor ou, em vez disso, investir.
/// [invest] diz qual das duas opções entra na projeção.
class Amortization extends Adjustment {
  final String targetId;

  /// Nome do financiamento (para exibir mesmo que ele seja apagado depois).
  final String targetName;
  double amount;
  @override
  YearMonth from;

  /// De quantos em quantos meses se repete (0 = uma vez só).
  int every;

  /// Último mês com pagamento extra, se repete (null = até o fim do financiamento).
  YearMonth? until;
  AmortizeGoal goal;
  bool invest;

  /// Rentabilidade do investimento ao ano e imposto sobre o ganho, como frações.
  double annualRate, taxRate;

  Amortization(
    super.id, {
    required this.targetId,
    required this.targetName,
    required this.amount,
    required this.from,
    this.every = 0,
    this.until,
    this.goal = AmortizeGoal.term,
    this.invest = false,
    this.annualRate = 0.10,
    this.taxRate = 0.15,
    super.enabled,
  });

  @override
  String get title => invest ? 'Investir em vez de amortizar' : 'Amortizar $targetName';

  List<ExtraAmortization> extrasFor(Debt debt) {
    final last = debt.lastMonth;
    final end = every == 0 ? from : (until == null || until! > last ? last : until!);
    return [
      if (amount > 0)
        for (var m = from; m <= end; m = m.add(math.max(1, every))) ExtraAmortization(m, amount, goal),
    ];
  }

  @override
  void applyTo(AppData d, FinanceCalculator base) {
    final debt = d.debts.where((x) => x.id == targetId).firstOrNull;
    final f = debt?.financing;
    if (debt == null || f == null) return;
    if (!invest) {
      f.extras.addAll(extrasFor(debt));
      return;
    }
    // Investe nos mesmos meses, os mesmos valores que iriam para o financiamento. Meses seguidos com o mesmo
    // valor viram um investimento só.
    final applied = AmortizationOutcome(debt, this).applied;
    for (var i = 0; i < applied.length;) {
      var j = i;
      while (j + 1 < applied.length &&
          applied[j + 1].month == applied[j].month.add(1) &&
          (applied[j + 1].extra - applied[i].extra).abs() < 0.005) {
        j++;
      }
      d.investments.add(
        Investment(
          id: 'sim-$id-$i',
          name: title,
          type: 'Simulação',
          expectedAnnualRate: annualRate,
          plannedMonthlyContribution: applied[i].extra,
          startMonth: applied[i].month,
          plannedUntil: applied[j].month,
        ),
      );
      i = j + 1;
    }
  }
}

/// As parcelas de um financiamento sem e com amortização extra.
class ScheduleComparison {
  final List<FinancingRow> before, after;
  ScheduleComparison(this.before, this.after);

  /// Meses em que houve amortização extra (a última pode ser menor: só o que faltava).
  late final List<FinancingRow> applied = after.where((r) => r.extra > 0).toList();
  double get total => applied.fold(0.0, (s, r) => s + r.extra);

  static double _paid(List<FinancingRow> rows) => rows.fold(0.0, (s, r) => s + r.payment + r.extra);

  /// Quanto se deixa de pagar: juros e, se houver, correção e seguros.
  late final double saved = _paid(before) - _paid(after);

  int get fewerInstallments => before.length - after.length;
  YearMonth get lastBefore => before.last.month;
  YearMonth get lastAfter => after.last.month;

  /// Parcela do mês seguinte à primeira amortização, sem e com ela (null se já quitou).
  double? get paymentBefore => _next(before);
  double? get paymentAfter => _next(after);
  double? _next(List<FinancingRow> rows) =>
      applied.isEmpty ? null : rows.where((r) => r.month == applied.first.month.add(1)).firstOrNull?.payment;
}

/// O que todas as amortizações ligadas no cenário fazem, juntas, com um financiamento.
class FinancingChange extends ScheduleComparison {
  final String id, name;
  FinancingChange(this.id, this.name, super.before, super.after);
}

/// Amortizar x investir o mesmo dinheiro: o que se deixa de pagar de juros e quanto ele renderia até o fim
/// original do financiamento. Não conta o que se faria com as parcelas que deixam de existir.
class AmortizationOutcome extends ScheduleComparison {
  final Amortization _a;

  AmortizationOutcome._(super.before, super.after, this._a);

  factory AmortizationOutcome(Debt debt, Amortization a) {
    final base = Debt.fromJson(debt.toJson());
    final sim = Debt.fromJson(debt.toJson());
    sim.financing!.extras.addAll(a.extrasFor(base));
    return AmortizationOutcome._(base.schedule, sim.schedule, a);
  }

  /// Rendimento do mesmo dinheiro até [lastBefore], antes do imposto.
  late final double grossYield = () {
    final r = monthlyRate(_a.annualRate);
    return applied.fold(0.0, (s, x) => s + x.extra * (math.pow(1 + r, lastBefore.diff(x.month)) - 1));
  }();

  /// Rendimento já sem o imposto sobre o ganho.
  double get netYield => grossYield > 0 ? grossYield * (1 - _a.taxRate) : grossYield;
}

/// Financiamentos que ainda têm parcelas depois de [from].
List<Debt> amortizable(AppData data, YearMonth from) =>
    data.debts.where((d) => d.financing != null && d.lastMonth > from).toList();

/// Parcelas que ainda dá para adiantar a partir de [from] (as que têm parcelas depois de [from]).
/// Financiamento fica de fora: ele amortiza.
List<ActiveInstallment> prepayable(FinanceCalculator calc, YearMonth from) {
  final financed = {for (final d in calc.data.debts) if (d.financing != null) d.id};
  return calc.installmentsIn(from).where((i) => i.remaining > 0 && !financed.contains(i.id)).toList();
}

/// Quantas parcelas restam DEPOIS de [from] para o alvo de um adiantamento.
int remainingAfter(FinanceCalculator calc, {required String targetId, required bool isDebt, required YearMonth from}) {
  if (isDebt) {
    final d = calc.data.debts.where((x) => x.id == targetId).firstOrNull;
    return d == null ? 0 : math.max(0, d.lastMonth.diff(from));
  }
  final e = calc.data.expenses.where((x) => x.id == targetId).firstOrNull;
  if (e == null) return 0;
  final last = lastChargeMonth(e, calc.cardOf(e));
  return last == null ? 0 : math.max(0, last.diff(from));
}

/// Valor normal da parcela do alvo de um adiantamento.
double parcelAmountOf(FinanceCalculator calc, {required String targetId, required bool isDebt}) {
  if (isDebt) return calc.data.debts.where((x) => x.id == targetId).firstOrNull?.monthlyPayment ?? 0;
  return calc.data.expenses.where((x) => x.id == targetId).firstOrNull?.amount ?? 0;
}

/// Copia os dados e aplica os ajustes ligados.
AppData applyScenario(AppData data, List<Adjustment> adjustments, {YearMonth? today}) {
  final copy = AppData.fromJson(data.toJson());
  copy.categories.add(Category(id: scenarioCategoryId, name: 'Simulação', group: ExpenseGroup.variable, color: 0xFF607D8B));
  final base = FinanceCalculator(data, today: today);
  for (final a in adjustments) {
    if (a.enabled) a.applyTo(copy, base);
  }
  return copy;
}

/// Projeção atual x projeção do cenário.
class ScenarioComparison {
  final List<ProjectionRow> base;
  final List<ProjectionRow> scenario;

  /// Quanto a mais (ou a menos, se negativo) se deve em Dívidas no fim do período, por causa do cenário.
  final double owedDiff;

  /// Financiamentos com amortização extra no cenário.
  final List<FinancingChange> amortized;
  ScenarioComparison(this.base, this.scenario, {this.owedDiff = 0, this.amortized = const []});

  YearMonth get lastMonth => scenario.last.month;

  double _avgNet(List<ProjectionRow> rows) => rows.fold(0.0, (s, r) => s + r.net) / rows.length;
  double get baseAvgNet => _avgNet(base);
  double get scenarioAvgNet => _avgNet(scenario);

  ProjectionRow _tightest(List<ProjectionRow> rows) => rows.reduce((a, b) => b.net < a.net ? b : a);
  ProjectionRow get baseTightest => _tightest(base);
  ProjectionRow get scenarioTightest => _tightest(scenario);

  ProjectionRow? _firstNegative(List<ProjectionRow> rows) => rows.where((r) => r.cash < 0).firstOrNull;
  ProjectionRow? get baseFirstNegative => _firstNegative(base);
  ProjectionRow? get scenarioFirstNegative => _firstNegative(scenario);

  /// Diferença de sobra em cada mês (cenário − atual).
  List<double> get netDiff => [for (var i = 0; i < scenario.length; i++) scenario[i].net - base[i].net];
}

ScenarioComparison compareScenario(AppData data, List<Adjustment> adjustments, YearMonth from, int months) {
  final base = FinanceCalculator(data, today: from).projection(from, months);
  final copy = applyScenario(data, adjustments, today: from);
  final sim = FinanceCalculator(copy, today: from).projection(from, months);
  final last = from.add(months - 1);
  double owed(AppData d) => d.debts.fold(0.0, (s, x) => s + x.outstandingAfter(last));
  final changed = {for (final d in copy.debts) d.id: d};
  return ScenarioComparison(
    base,
    sim,
    owedDiff: owed(copy) - owed(data),
    amortized: [
      for (final d in data.debts)
        if (changed[d.id] case final x? when x.financing != null && x.schedule.any((r) => r.extra > 0))
          FinancingChange(d.id, d.name, d.schedule, x.schedule),
    ],
  );
}
