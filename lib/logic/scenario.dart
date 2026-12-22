import 'dart:math' as math;

import '../models/models.dart';
import '../utils/month.dart';
import 'billing.dart';
import 'finance.dart';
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
      if (debt == null) return;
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

/// Parcelas que ainda dá para adiantar a partir de [from] (as que têm parcelas depois de [from]).
List<ActiveInstallment> prepayable(FinanceCalculator calc, YearMonth from) =>
    calc.installmentsIn(from).where((i) => i.remaining > 0).toList();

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
  ScenarioComparison(this.base, this.scenario);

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
  final sim = FinanceCalculator(applyScenario(data, adjustments, today: from), today: from).projection(from, months);
  return ScenarioComparison(base, sim);
}
