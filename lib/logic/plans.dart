import 'dart:math' as math;

import '../models/models.dart';
import '../utils/month.dart';
import 'billing.dart';
import 'finance.dart';

/// Rentabilidade sugerida para uma caixinha nova (renda fixa perto do CDI).
const defaultSavingsRate = 0.14;

enum PlanStatus { saving, overdue, paying, paidOff }

extension PlanStatusX on PlanStatus {
  String get label => switch (this) {
    PlanStatus.saving => 'Planejando',
    PlanStatus.overdue => 'Data passou',
    PlanStatus.paying => 'Comprado',
    PlanStatus.paidOff => 'Quitado',
  };
}

/// Um mês no cronograma de um plano.
class PlanMonth {
  final YearMonth month;

  /// Aporte planejado na caixinha.
  double saving = 0;

  /// Parcela (ou valor à vista) cobrada no mês.
  double charge = 0;

  /// Parte da parcela paga com resgate da caixinha.
  double covered = 0;

  PlanMonth(this.month);

  /// Quanto da parcela pesa no orçamento.
  double get load => charge - covered;

  /// Quanto sai do bolso no mês: aporte + parte da parcela não coberta.
  double get outOfPocket => saving + load;
}

/// Situação calculada de um plano de compra.
class PlanOutlook {
  final PurchasePlan plan;
  final Investment? savings;
  final PlanStatus status;
  final double price;

  /// Valor da caixinha hoje.
  final double savedNow;

  /// Valor que a caixinha deve ter na data da compra.
  final double savedAtPurchase;

  /// Aporte mensal necessário para juntar o preço até a data (0 se não há tempo).
  final double requiredMonthly;
  final int savingMonths;

  /// Fração do preço paga pela caixinha (0 a 1).
  final double coverage;
  final List<PlanMonth> months;

  PlanOutlook({
    required this.plan,
    required this.savings,
    required this.status,
    required this.price,
    required this.savedNow,
    required this.savedAtPurchase,
    required this.requiredMonthly,
    required this.savingMonths,
    required this.coverage,
    required this.months,
  });

  late final Map<YearMonth, PlanMonth> _byMonth = {for (final m in months) m.month: m};
  PlanMonth? at(YearMonth ym) => _byMonth[ym];

  List<PlanMonth> get chargeMonths => months.where((m) => m.charge > 0).toList();
  YearMonth? get firstCharge => chargeMonths.firstOrNull?.month;
  YearMonth? get lastCharge => chargeMonths.lastOrNull?.month;

  /// Maior valor que a compra pesa no orçamento em um mês (parcelas não cobertas).
  /// Frações de centavo (arredondamento do rendimento) contam como zero.
  double get monthlyLoad {
    final v = months.fold(0.0, (s, m) => math.max(s, m.load));
    return v < 0.005 ? 0 : v;
  }

  /// Meses em que a compra pesa no orçamento.
  List<PlanMonth> get loadedMonths => months.where((m) => m.load >= 0.005).toList();
  bool get coveredBySavings => chargeMonths.isNotEmpty && monthlyLoad == 0;

  /// Progresso da caixinha até o preço (0 a 1).
  double get progress => price > 0 ? (savedNow / price).clamp(0.0, 1.0) : 0;
}

/// Uma forma de pagar o plano, para comparar em "Posso comprar?".
class PlanScenario {
  final String label;
  final int installments;
  final bool usesSavings;
  final double price;
  final double monthlySaving;
  final int savingMonths;

  /// Quanto já estava guardado na caixinha.
  final double alreadySaved;

  /// Saída extra em cada mês (aportes + parcelas não cobertas pela caixinha).
  final Map<YearMonth, double> impact;
  final bool isCurrent;

  /// Mês em destaque e quanto sobra nele (receitas − saídas previstas, já com a compra): o pior mês
  /// que a compra deixa no vermelho ou, se ela não deixa nenhum, o mês mais apertado.
  final YearMonth? tightestMonth;
  final double? tightestLeft;

  /// Quanto sobraria nesse mês sem a compra.
  final double? tightestBase;

  PlanScenario({
    required this.label,
    required this.installments,
    required this.usesSavings,
    required this.price,
    required this.monthlySaving,
    required this.savingMonths,
    required this.alreadySaved,
    required this.impact,
    required this.isCurrent,
    required this.tightestMonth,
    required this.tightestLeft,
    required this.tightestBase,
  });

  /// A compra deixa no vermelho um mês que, sem ela, fecharia no azul.
  bool get causesRed => (tightestBase ?? 0) >= 0 && (tightestLeft ?? 0) < 0;

  double get outOfPocket => impact.values.fold(0.0, (s, v) => s + v);

  /// Rendimento da caixinha que ajudou a pagar.
  double get interest => usesSavings ? math.max(0, price - outOfPocket - alreadySaved) : 0;

  double get maxMonthly => impact.values.fold(0.0, math.max);

  /// O mês mais apertado já fica no vermelho mesmo sem a compra.
  bool get alreadyRed => (tightestBase ?? 0) < 0;
  YearMonth? get firstMonth => impact.keys.isEmpty ? null : impact.keys.reduce((a, b) => a < b ? a : b);
  YearMonth? get lastMonth => impact.keys.isEmpty ? null : impact.keys.reduce((a, b) => a > b ? a : b);
}

/// Meses de cobrança de uma compra feita em [date] em [n] vezes.
List<YearMonth> chargeMonthsOf(DateTime date, CreditCard? card, int n) {
  final first = chargeMonth(date, card);
  return [for (var i = 0; i < math.max(1, n); i++) first.add(i)];
}

extension PlanMath on FinanceCalculator {
  Investment? savingsOf(PurchasePlan p) =>
      p.savingsId == null ? null : data.investments.where((i) => i.id == p.savingsId).firstOrNull;

  /// Plano que usa [inv] como caixinha, se houver.
  PurchasePlan? planOfSavings(Investment inv) => data.plans.where((p) => p.savingsId == inv.id).firstOrNull;

  /// Primeiro mês em que ainda dá para aportar: hoje ou o início da aplicação.
  YearMonth savingStart(Investment inv) => inv.startMonth > today ? inv.startMonth : today;

  /// Valor da aplicação no início de [m], antes do aporte do mês.
  double valueBefore(Investment inv, YearMonth m) =>
      m <= inv.startMonth ? inv.initialAmount : performanceOf(inv, m.add(-1)).currentValue;

  /// Quanto a caixinha deve ter para uma compra em [target]: aportes planejados (ou os reais, se maiores)
  /// até o mês anterior, rendendo a taxa esperada, mais o que já foi aportado no próprio mês.
  double savingsValueAt(Investment inv, YearMonth target) {
    final begin = savingStart(inv);
    var v = valueBefore(inv, begin);
    if (target < begin) return v;
    final r = monthlyRate(inv.expectedAnnualRate);
    for (var m = begin; m < target; m = m.add(1)) {
      v = v * (1 + r) + math.max(inv.plannedFor(m), inv.contributions[m.key] ?? 0) - (inv.withdrawals[m.key] ?? 0);
    }
    return v + (inv.contributions[target.key] ?? 0);
  }

  /// Aporte mensal para a caixinha chegar em [price] até [target] (0 se não há meses para juntar).
  double requiredSaving(Investment inv, double price, YearMonth target) {
    final begin = savingStart(inv);
    final months = target.diff(begin);
    if (months <= 0) return 0;
    return requiredMonthlyContribution(
      target: price,
      initial: valueBefore(inv, begin),
      annualRate: inv.expectedAnnualRate,
      months: months,
    );
  }

  PlanOutlook planOutlook(PurchasePlan p) => planCache[p.id] ??= _outlook(p);

  PlanOutlook _outlook(PurchasePlan p) {
    final inv = savingsOf(p);
    final byMonth = <YearMonth, PlanMonth>{};
    PlanMonth at(YearMonth m) => byMonth.putIfAbsent(m, () => PlanMonth(m));
    final savedNow = inv == null ? 0.0 : performanceOf(inv, today).currentValue;

    late final PlanStatus status;
    var savedAt = 0.0, required = 0.0, coverage = 0.0;
    var savingMonths = 0;

    final expense = p.expenseId == null ? null : data.expenses.where((e) => e.id == p.expenseId).firstOrNull;
    if (p.bought) {
      coverage = p.price > 0 ? (p.savingsUsed / p.price).clamp(0.0, 1.0) : 0;
      savedAt = p.savingsUsed;
      YearMonth? last;
      if (expense != null) {
        final card = cardOf(expense);
        last = lastChargeMonth(expense, card);
        for (var m = firstChargeMonth(expense, card); last != null && m <= last; m = m.add(1)) {
          final o = occurrenceIn(expense, m, card);
          if (o == null) continue;
          at(m)
            ..charge = o.amount
            ..covered = math.min(o.amount, p.withdrawals[m.key] ?? 0);
        }
      }
      status = last == null || last < today ? PlanStatus.paidOff : PlanStatus.paying;
    } else {
      final price = p.plannedPrice;
      if (inv != null) {
        savedAt = savingsValueAt(inv, p.purchaseMonth);
        required = requiredSaving(inv, price, p.purchaseMonth);
        final begin = savingStart(inv);
        savingMonths = math.max(0, p.purchaseMonth.diff(begin));
        for (var m = begin; m < p.purchaseMonth; m = m.add(1)) {
          final c = inv.plannedFor(m);
          if (c > 0) at(m).saving = c;
        }
        coverage = price > 0 ? (savedAt / price).clamp(0.0, 1.0) : 0;
      }
      final months = chargeMonthsOf(p.date, cardById(p.cardId), p.installments);
      final parcel = price / months.length;
      for (final m in months) {
        at(m)
          ..charge += parcel
          ..covered += parcel * coverage;
      }
      status = p.purchaseMonth < today ? PlanStatus.overdue : PlanStatus.saving;
    }

    return PlanOutlook(
      plan: p,
      savings: inv,
      status: status,
      price: p.price,
      savedNow: savedNow,
      savedAtPurchase: savedAt,
      requiredMonthly: required,
      savingMonths: savingMonths,
      coverage: coverage,
      months: byMonth.values.toList()..sort((a, b) => a.month.compareTo(b.month)),
    );
  }

  /// Quanto os planos ainda não comprados pesam no orçamento de [ym] (orçamento da categoria
  /// "Compras planejadas"). Os já comprados entram pelo lançamento real e pelos resgates.
  double planLoad(YearMonth ym) => data.plans.where((p) => !p.bought).fold(0.0, (s, p) => s + (planOutlook(p).at(ym)?.load ?? 0));

  /// Opções de pagamento para comparar antes de comprar.
  List<PlanScenario> planScenarios(PurchasePlan p) {
    // Base de comparação: tudo menos este plano e os aportes planejados da caixinha dele.
    final base = FinanceCalculator(
      AppData(
        categories: data.categories,
        cards: data.cards,
        incomes: data.incomes,
        expenses: data.expenses,
        debts: data.debts,
        investments: [
          for (final i in data.investments)
            i.id == p.savingsId
                ? Investment(
                    id: i.id,
                    name: i.name,
                    type: i.type,
                    expectedAnnualRate: i.expectedAnnualRate,
                    initialAmount: i.initialAmount,
                    startMonth: i.startMonth,
                    contributions: i.contributions,
                    balances: i.balances,
                    withdrawals: i.withdrawals,
                  )
                : i,
        ],
        plans: data.plans.where((x) => x.id != p.id).toList(),
        settings: data.settings,
        openingBalances: data.openingBalances,
      ),
      today: today,
    );

    final inv = savingsOf(p);
    final rate = inv?.expectedAnnualRate ?? defaultSavingsRate;
    final begin = inv == null ? today : savingStart(inv);
    final saved = inv == null ? 0.0 : valueBefore(inv, begin);
    final target = p.purchaseMonth;
    final months = math.max(0, target.diff(begin));
    final card = cardById(p.cardId);

    PlanScenario make(String label, int n, bool withSavings) {
      final price = p.priceFor(n);
      final impact = <YearMonth, double>{};
      var monthly = 0.0, coverage = 0.0;
      if (withSavings) {
        monthly = months > 0 ? requiredMonthlyContribution(target: price, initial: saved, annualRate: rate, months: months) : 0;
        for (var m = begin; m < target; m = m.add(1)) {
          if (monthly > 0) impact[m] = (impact[m] ?? 0) + monthly;
        }
        final projected = futureValue(initial: saved, monthlyContribution: monthly, annualRate: rate, months: months);
        coverage = price > 0 ? (projected / price).clamp(0.0, 1.0) : 0;
      }
      final charges = chargeMonthsOf(p.date, card, n);
      final net = price / charges.length * (1 - coverage);
      if (net > 0.005) {
        for (final m in charges) {
          impact[m] = (impact[m] ?? 0) + net;
        }
      }

      YearMonth? tight;
      double? left, baseLeft;
      bool turnsRed(double b, double l) => b >= 0 && l < 0;
      for (final e in impact.entries) {
        final b = base.month(e.key).balanceExpected;
        final l = b - e.value;
        final better =
            left == null ||
            (turnsRed(b, l) && !turnsRed(baseLeft!, left)) ||
            (turnsRed(b, l) == turnsRed(baseLeft!, left) && l < left);
        if (better) {
          left = l;
          baseLeft = b;
          tight = e.key;
        }
      }
      return PlanScenario(
        label: label,
        installments: n,
        usesSavings: withSavings,
        price: price,
        monthlySaving: monthly,
        savingMonths: withSavings ? months : 0,
        alreadySaved: withSavings ? saved : 0,
        impact: impact,
        isCurrent: n == p.installments && withSavings == (inv != null),
        tightestMonth: tight,
        tightestLeft: left,
        tightestBase: baseLeft,
      );
    }

    final canSave = inv != null || months > 0;
    final counts = {if (p.installments > 1) p.installments, 3, 6, 10, 12}.toList()..sort();
    return [
      make('À vista, sem caixinha', 1, false),
      if (canSave) make(months > 0 ? 'Juntar na caixinha e pagar à vista' : 'À vista com a caixinha', 1, true),
      for (final n in counts) make('$n× sem caixinha', n, false),
      if (canSave && p.installments > 1)
        make(
          months > 0 ? 'Juntar na caixinha e parcelar em ${p.installments}×' : '${p.installments}× com a caixinha',
          p.installments,
          true,
        ),
    ];
  }
}
