import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/import/importer.dart';
import 'package:money_buddy/import/statement_parser.dart';
import 'package:money_buddy/logic/finance.dart';
import 'package:money_buddy/logic/plans.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final jan = YearMonth(2027, 1);
  final jul = YearMonth(2027, 7);
  final aug = YearMonth(2027, 8);
  final nov = YearMonth(2027, 11);
  final dec = YearMonth(2027, 12);

  // Fecha dia 3, vence dia 10: compra em 15/07 vence em agosto.
  CreditCard nubank() => CreditCard(id: 'nu', name: 'Nubank', closingDay: 3, dueDay: 10, color: 0);

  AppData base({List<PurchasePlan>? plans, List<Investment>? investments}) => AppData(
        categories: [
          Category(id: PurchasePlan.categoryId, name: PurchasePlan.categoryName, group: ExpenseGroup.variable, color: 0),
        ],
        cards: [nubank()],
        incomes: [Income(id: 'i', description: 'Salário', amount: 5000, startMonth: YearMonth(2026, 1))],
        plans: plans,
        investments: investments,
      );

  PurchasePlan trip({String? savingsId, int n = 4, double discount = 0}) => PurchasePlan(
        id: 'p',
        name: 'Viagem',
        amount: 3000,
        cashDiscount: discount,
        date: DateTime(2027, 7, 15),
        installments: n,
        cardId: 'nu',
        savingsId: savingsId,
      );

  group('plano sem caixinha', () {
    test('parcelas pesam no orçamento a partir do vencimento da fatura', () {
      final calc = FinanceCalculator(base(plans: [trip()]), today: jan);
      expect(calc.planLoad(jul), 0);
      for (var m = aug; m <= nov; m = m.add(1)) {
        expect(calc.planLoad(m), closeTo(750, 0.001), reason: '$m');
      }
      expect(calc.planLoad(dec), 0);
      // Entra no saldo previsto pelo orçamento da categoria "Compras planejadas".
      expect(calc.month(aug).balanceExpected, closeTo(5000 - 750, 0.001));
      expect(calc.month(aug).balanceActual, 5000);

      final o = calc.planOutlook(trip());
      expect(o.status, PlanStatus.saving);
      expect(o.firstCharge, aug);
      expect(o.lastCharge, nov);
      expect(o.monthlyLoad, closeTo(750, 0.001));
    });

    test('à vista usa o desconto', () {
      final p = trip(n: 1, discount: 0.05);
      final calc = FinanceCalculator(base(plans: [p]), today: jan);
      expect(p.plannedPrice, closeTo(2850, 0.001));
      expect(calc.planLoad(aug), closeTo(2850, 0.001));
    });
  });

  group('caixinha', () {
    test('com o aporte necessário, a caixinha cobre tudo e as parcelas não pesam', () {
      final inv = Investment(id: 'cx', name: 'Caixinha', type: 'Tesouro Direto', expectedAnnualRate: 0.12, startMonth: jan);
      final data = base(plans: [trip(savingsId: 'cx')], investments: [inv]);
      final calc0 = FinanceCalculator(data, today: jan);
      final required = calc0.requiredSaving(inv, 3000, jul);
      // 6 meses (jan a jun) rendendo: menos que 3000/6.
      expect(required, lessThan(500));
      expect(required, greaterThan(470));

      inv
        ..plannedMonthlyContribution = required
        ..plannedUntil = jul.add(-1);
      final calc = FinanceCalculator(data, today: jan);
      expect(calc.savingsValueAt(inv, jul), closeTo(3000, 0.01));
      expect(calc.planLoad(aug), closeTo(0, 0.01));
      expect(calc.investPlanned(YearMonth(2027, 3)), closeTo(required, 0.001));
      expect(calc.investPlanned(jul), 0);
      final o = calc.planOutlook(data.plans.first);
      expect(o.coveredBySavings, isTrue);
      expect(o.savingMonths, 6);
      expect(o.at(YearMonth(2027, 2))!.saving, closeTo(required, 0.001));
    });

    test('caixinha parcial abate proporcionalmente cada parcela', () {
      final inv = Investment(id: 'cx', name: 'Caixinha', type: 'Outros', expectedAnnualRate: 0, initialAmount: 1800, startMonth: jan);
      final calc = FinanceCalculator(base(plans: [trip(savingsId: 'cx')], investments: [inv]), today: jan);
      final o = calc.planOutlook(calc.data.plans.first);
      expect(o.coverage, closeTo(0.6, 0.0001));
      expect(calc.planLoad(aug), closeTo(300, 0.001));
      expect(o.at(aug)!.covered, closeTo(450, 0.001));
    });

    test('resgates reduzem o valor da aplicação', () {
      final inv = Investment(
        id: 'cx',
        name: 'Caixinha',
        type: 'Outros',
        expectedAnnualRate: 0,
        initialAmount: 1000,
        startMonth: jan,
        withdrawals: {'2027-02': 400},
      );
      expect(performanceOf(inv, YearMonth(2027, 3)).currentValue, closeTo(600, 0.001));
      expect(performanceOf(inv, YearMonth(2027, 3)).invested, closeTo(600, 0.001));
    });
  });

  group('compra (AppState)', () {
    late AppState s;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      s = AppState();
      await s.load();
      s.data = base(investments: [
        Investment(id: 'cx', name: 'Caixinha', type: 'Outros', expectedAnnualRate: 0, initialAmount: 1800, startMonth: jan),
      ]);
    });

    test('comprar parcelado com caixinha lança gasto e resgates; desfazer remove', () {
      final p = trip(savingsId: 'cx');
      s.upsertPlan(p);
      s.buyPlan(p, date: DateTime(2027, 7, 15), total: 3000, installments: 4, cardId: 'nu', savingsUsed: 1800);

      final e = s.data.expenses.single;
      expect(e.categoryId, PurchasePlan.categoryId);
      expect(e.amount, 750);
      expect(e.installments, 4);
      final inv = s.data.investments.single;
      expect(inv.withdrawals, {'2027-08': 450.0, '2027-09': 450.0, '2027-10': 450.0, '2027-11': 450.0});
      expect(inv.plannedUntil, YearMonth(2027, 6));

      final calc = FinanceCalculator(s.data, today: jan);
      final m = calc.month(aug);
      expect(m.investWithdrawn, 450);
      // Parcela de 750, 450 vêm da caixinha: só 300 pesam.
      expect(m.balanceActual, closeTo(5000 - 300, 0.001));
      expect(m.balanceExpected, closeTo(5000 - 300, 0.001));
      expect(calc.planLoad(aug), 0); // já comprado: entra pelo lançamento real
      expect(calc.planOutlook(p).status, PlanStatus.paying);

      s.undoPurchase(p);
      expect(s.data.expenses, isEmpty);
      expect(inv.withdrawals, isEmpty);
      expect(p.bought, isFalse);
    });

    test('importar a parcela da fatura vincula ao plano em vez de duplicar', () {
      final p = trip();
      s.upsertPlan(p);
      final statement = ParsedStatement(bank: 'Nubank', items: [
        StatementItem(
          date: DateTime(2027, 7, 18),
          description: 'Agencia de viagens - Parcela 1/4',
          baseDescription: 'Agencia de viagens',
          amount: 762.5,
          kind: ItemKind.purchase,
          installment: 1,
          installments: 4,
        ),
        StatementItem(
          date: DateTime(2027, 7, 20),
          description: 'Mercado',
          baseDescription: 'Mercado',
          amount: 762.5,
          kind: ItemKind.purchase,
        ),
      ]);
      final cands = analyzeStatement(
        statement: statement,
        invoiceMonth: aug,
        cardId: 'nu',
        existing: s.data.expenses,
        plans: s.data.plans,
        cards: s.data.cards,
      );
      expect(cands.first.plan?.id, 'p');
      expect(cands.first.linksPlan, isTrue);
      expect(cands.last.plan, isNull);

      s.linkPlanToImport(p, expenseFromCandidate(cands.first, cardId: 'nu', bank: 'Nubank', invoiceMonth: aug, newId: newId));
      expect(p.bought, isTrue);
      expect(p.paidTotal, 3050);
      final e = s.data.expenses.single;
      expect(e.importKey, cands.first.key);
      expect(e.categoryId, PurchasePlan.categoryId);

      // Na próxima fatura, a parcela 2/4 é reconhecida como já importada.
      final next = analyzeStatement(
        statement: ParsedStatement(bank: 'Nubank', items: [
          StatementItem(
            date: DateTime(2027, 7, 18),
            description: 'Agencia de viagens - Parcela 2/4',
            baseDescription: 'Agencia de viagens',
            amount: 762.5,
            kind: ItemKind.purchase,
            installment: 2,
            installments: 4,
          ),
        ]),
        invoiceMonth: aug.add(1),
        cardId: 'nu',
        existing: s.data.expenses,
        plans: s.data.plans,
        cards: s.data.cards,
      );
      expect(next.single.status, ImportStatus.duplicate);
    });

    test('compra registrada à mão é vinculada quando a fatura chega', () {
      final p = trip(savingsId: 'cx');
      s.upsertPlan(p);
      s.buyPlan(p, date: DateTime(2027, 7, 15), total: 3000, installments: 4, cardId: 'nu', savingsUsed: 1800);
      final item = StatementItem(
        date: DateTime(2027, 7, 16),
        description: 'Agencia - Parcela 1/4',
        baseDescription: 'Agencia',
        amount: 750,
        kind: ItemKind.purchase,
        installment: 1,
        installments: 4,
      );
      final match = matchPlan(item: item, firstCharge: aug, cardId: 'nu', plans: s.data.plans, expenses: s.data.expenses, cards: s.data.cards);
      expect(match?.id, 'p');
      // Outro número de parcelas não casa.
      final other = StatementItem(
        date: DateTime(2027, 7, 16),
        description: 'Agencia - Parcela 1/3',
        baseDescription: 'Agencia',
        amount: 1000,
        kind: ItemKind.purchase,
        installment: 1,
        installments: 3,
      );
      expect(matchPlan(item: other, firstCharge: aug, cardId: 'nu', plans: s.data.plans, expenses: s.data.expenses), isNull);
    });
  });

  test('cenários de "Posso comprar?"', () {
    final calc = FinanceCalculator(base(plans: [trip(discount: 0.05)]), today: jan);
    final sc = calc.planScenarios(calc.data.plans.first);
    final labels = sc.map((x) => x.label).toList();
    expect(labels, [
      'À vista, sem caixinha',
      'Juntar na caixinha e pagar à vista',
      '3× sem caixinha',
      '4× sem caixinha',
      '6× sem caixinha',
      '10× sem caixinha',
      '12× sem caixinha',
      'Juntar na caixinha e parcelar em 4×',
    ]);
    final cash = sc.first;
    expect(cash.impact, {aug: closeTo(2850, 0.001)});
    expect(cash.tightestMonth, aug);
    expect(cash.tightestLeft, closeTo(5000 - 2850, 0.001));

    final current = sc.singleWhere((x) => x.isCurrent);
    expect(current.label, '4× sem caixinha');
    expect(current.maxMonthly, closeTo(750, 0.001));

    final save = sc[1];
    expect(save.savingMonths, 6);
    expect(save.impact.keys.every((m) => m < jul), isTrue); // só aportes antes da compra
    expect(save.interest, greaterThan(0));
    expect(save.outOfPocket + save.interest, closeTo(2850, 0.01));
  });

  test('plano e resgates sobrevivem ao backup (JSON)', () {
    final inv = Investment(
      id: 'cx',
      name: 'Caixinha',
      type: 'Outros',
      expectedAnnualRate: 0.1,
      startMonth: jan,
      withdrawals: {'2027-08': 450},
      plannedUntil: YearMonth(2027, 6),
    );
    final p = trip(savingsId: 'cx')
      ..expenseId = 'e'
      ..paidTotal = 3000
      ..savingsUsed = 1800
      ..withdrawals = {'2027-08': 450};
    final back = AppData.fromJson(jsonDecode(jsonEncode(base(plans: [p], investments: [inv]).toJson())));
    final p2 = back.plans.single;
    expect(p2.name, 'Viagem');
    expect(p2.installments, 4);
    expect(p2.savingsId, 'cx');
    expect(p2.bought, isTrue);
    expect(p2.savingsUsed, 1800);
    expect(p2.withdrawals, {'2027-08': 450.0});
    expect(back.investments.single.withdrawals, {'2027-08': 450.0});
    expect(back.investments.single.plannedUntil, YearMonth(2027, 6));
  });
}
