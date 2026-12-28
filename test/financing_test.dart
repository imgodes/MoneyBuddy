import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:money_buddy/logic/finance.dart';
import 'package:money_buddy/logic/financing.dart';
import 'package:money_buddy/logic/installments.dart';
import 'package:money_buddy/logic/scenario.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/utils/month.dart';

/// Valores de referência: calculadora de amortização do Investidor Sardinha, com R$ 200.000,00 a 11,5% a.a. em
/// 360 parcelas a partir de dez/2026 e R$ 20.000,00 de amortização na parcela 12 (exemplo fictício).
void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final dec = YearMonth(2026, 12);
  final nov27 = YearMonth(2027, 11);

  Debt debt(AmortizationSystem system, {double correction = 0, double fees = 0}) => Debt(
    id: 'casa',
    name: 'Apartamento',
    monthlyPayment: 0,
    totalInstallments: 360,
    firstMonth: dec,
    financing: Financing(principal: 200000, system: system, rate: 0.115, correction: correction, fees: fees),
  );

  Amortization extra({AmortizeGoal goal = AmortizeGoal.term, int every = 0, YearMonth? until, bool invest = false}) =>
      Amortization(
        'a',
        targetId: 'casa',
        targetName: 'Apartamento',
        amount: 20000,
        from: nov27,
        every: every,
        until: until,
        goal: goal,
        invest: invest,
      );

  double interest(List<FinancingRow> rows) => rows.fold(0.0, (s, r) => s + r.interest);
  // A calculadora não arredonda cada parcela; aqui a parcela é em centavos, então o total pode mudar R$ 1 ou 2.
  Matcher about(double v) => closeTo(v, 2);

  group('tabela do contrato', () {
    test('SAC', () {
      final rows = debt(AmortizationSystem.sac).schedule;
      expect(rows.length, 360);
      expect(rows.first.interest, closeTo(1822.49, 0.005));
      expect(rows.first.payment, 2378.05);
      expect(rows[1].payment, 2372.99);
      expect(rows.last.payment, 560.62);
      expect(rows.last.balance, 0);
      expect(interest(rows), closeTo(328960.11, 0.01));
    });

    test('Price', () {
      final rows = debt(AmortizationSystem.price).schedule;
      expect(rows.map((r) => r.payment).toSet(), {1894.82});
      expect(rows[1].amortization, closeTo(72.99, 0.005));
      expect(rows.last.balance, 0);
      expect(interest(rows), closeTo(482136.80, 0.01));
    });

    test('correção pela TR sobe a parcela e o saldo', () {
      final price = debt(AmortizationSystem.price, correction: 0.001).schedule;
      expect(price.first.payment, 1896.72);
      expect(price.first.balance, closeTo(200127.60, 0.005));
      expect(price.last.payment, 2715.42);
      expect(interest(price), closeTo(560020.18, 0.01));
      final sac = debt(AmortizationSystem.sac, correction: 0.001).schedule;
      expect(sac.first.payment, 2380.43);
      expect(sac.last.payment, 803.41);
      expect(interest(sac), closeTo(372488.28, 0.01));
    });

    test('taxa mensal, sem juros e seguros', () {
      final f = Financing(principal: 1200, system: AmortizationSystem.price, rate: 0.01, rateIsMonthly: true, fees: 5);
      expect(f.schedule(dec, 12).first.payment, 111.62); // 106,62 + 5
      final zero = Financing(principal: 1200, system: AmortizationSystem.price, rate: 0).schedule(dec, 12);
      expect(zero.map((r) => r.payment).toSet(), {100.0});
      expect(zero.last.balance, 0);
    });
  });

  group('amortização extra', () {
    test('reduzir o prazo', () {
      final sac = AmortizationOutcome(debt(AmortizationSystem.sac), extra());
      expect(sac.fewerInstallments, 36);
      expect(sac.lastAfter, YearMonth(2053, 11));
      expect(sac.saved, about(60233.42));
      final price = AmortizationOutcome(debt(AmortizationSystem.price), extra());
      expect(price.fewerInstallments, 130);
      expect(price.lastAfter, YearMonth(2046, 1));
      expect(price.after.last.payment, 1393.73);
      expect(price.saved, about(226828.27));
    });

    test('reduzir a parcela', () {
      final price = AmortizationOutcome(debt(AmortizationSystem.price), extra(goal: AmortizeGoal.payment));
      expect(price.fewerInstallments, 0);
      expect(price.paymentBefore, 1894.82);
      expect(price.paymentAfter, 1704.47);
      expect(price.saved, about(46242.23));
      final tr = AmortizationOutcome(
        debt(AmortizationSystem.sac, correction: 0.001),
        extra(goal: AmortizeGoal.payment),
      );
      expect(tr.after.last.payment, 721.29);
      expect(tr.saved, about(39789.45));
    });

    test('repetida: para quando quita, e a última paga só o que falta', () {
      final o = AmortizationOutcome(debt(AmortizationSystem.sac), extra(every: 12));
      expect(o.applied.first.month, nov27);
      expect(o.applied[1].month, YearMonth(2028, 11));
      expect(o.after.last.balance, 0);
      expect(o.after.fold(0.0, (s, r) => s + r.amortization + r.extra), closeTo(200000, 0.01));
      final two = AmortizationOutcome(debt(AmortizationSystem.sac), extra(every: 12, until: YearMonth(2028, 12)));
      expect(two.total, 40000);
      // Maior que o saldo: quita no mês.
      final all = AmortizationOutcome(debt(AmortizationSystem.sac), extra()..amount = 900000);
      expect(all.lastAfter, nov27);
      expect(all.total, closeTo(193333.33, 0.01));
      expect(all.paymentAfter, isNull);
    });

    test('investir: rende até o fim original e desconta o imposto só do ganho', () {
      final o = AmortizationOutcome(debt(AmortizationSystem.sac), extra());
      // 29 anos a 10% a.a.
      expect(o.grossYield, closeTo(20000 * (15.863092972 - 1), 0.5));
      expect(o.netYield, closeTo(o.grossYield * 0.85, 0.001));
    });
  });

  test('saldo informado pelo banco recalcula as parcelas seguintes', () {
    final d = debt(AmortizationSystem.sac);
    d.financing!
      ..balance = 150000
      ..balanceMonth = nov27;
    expect(d.schedule.first.payment, 2378.05);
    expect(d.outstandingAfter(nov27), 150000);
    expect(d.schedule[12].amortization, closeTo(150000 / 348, 0.001));
    expect(d.schedule.length, 360);
    expect(d.schedule.last.balance, 0);
    // Antes da primeira parcela, vale no lugar do valor financiado.
    d.financing!.balanceMonth = dec.add(-1);
    expect(d.schedule.first.amortization, closeTo(150000 / 360, 0.001));
    expect(d.outstandingAfter(dec.add(-1)), 150000);
  });

  test('JSON: ida e volta, e dívida antiga continua com parcela fixa', () {
    final d = debt(AmortizationSystem.sac, correction: 0.001, fees: 80);
    d.financing!
      ..balance = 150000
      ..balanceMonth = nov27
      ..extras.add(ExtraAmortization(nov27, 1000, AmortizeGoal.term));
    final back = Debt.fromJson(d.toJson());
    expect(back.toJson(), d.toJson());
    expect(back.financing!.extras, isEmpty);
    expect(back.financing!.balanceMonth, nov27);

    final old = Debt.fromJson({
      'id': 'd', 'name': 'Empréstimo', 'monthlyPayment': 500, 'totalInstallments': 3, 'firstMonth': '2026-12', //
    });
    expect(old.financing, isNull);
    expect(old.toJson().containsKey('financing'), isFalse);
    expect(old.plannedFor(dec), 500);
    expect(old.remainingBalance(dec), 1000);
    expect(old.lastMonth, YearMonth(2027, 2));
  });

  group('no resto do app', () {
    AppData data() => AppData(
      incomes: [Income(id: 'i', description: 'Salário', amount: 9000, startMonth: dec)],
      debts: [debt(AmortizationSystem.sac)],
      openingBalances: {dec.key: 50000},
    );

    test('a parcela do mês segue a tabela', () {
      final calc = FinanceCalculator(data(), today: dec);
      expect(calc.debtPlanned(dec), 2378.05);
      expect(calc.debtPlanned(dec.add(1)), 2372.99);
      expect(calc.debtPlanned(dec.add(-1)), 0);
      final item = calc.installmentsIn(dec).single;
      expect(item.amount, 2378.05);
      expect(item.remaining, 359);
      expect(item.remainingAmount, about(528960.11 - 2378.05));
      expect(prepayable(calc, dec), isEmpty);
      expect(amortizable(calc.data, dec).single.id, 'casa');
    });

    test('amortizar sai do mês e baixa as parcelas seguintes', () {
      final d = data();
      final a = extra(goal: AmortizeGoal.payment)..from = dec;
      final c = compareScenario(d, [a], dec, 24);
      expect(c.netDiff.first, closeTo(-20000, 0.01));
      expect(c.netDiff[1], closeTo(20000 / 359 + 20000 * 0.00911243, 0.02));
      expect(c.scenario.last.invested, 0);
      expect(d.debts.single.financing!.extras, isEmpty);
    });

    test('amortizar no mês em que se pagou outro valor soma os dois', () {
      final d = data();
      d.debts.single.paidAmounts[dec.key] = 2500;
      expect(FinanceCalculator(d, today: dec).month(dec).balanceExpected, 9000 - 2500);
      final c = compareScenario(d, [extra()..from = dec], dec, 3);
      expect(c.base.first.debts, 2500);
      expect(c.netDiff.first, closeTo(-20000, 0.01));
    });

    test('investir tira o mesmo dinheiro da conta e não mexe no financiamento', () {
      final once = compareScenario(data(), [extra(invest: true)..from = dec], dec, 13);
      expect(once.netDiff.first, closeTo(-20000, 0.01));
      expect(once.netDiff.skip(1).every((v) => v.abs() < 0.005), isTrue);
      expect(once.scenario.last.invested, closeTo(22000, 0.01)); // 12 meses a 10% a.a.
      final monthly = extra(invest: true, every: 1, until: dec.add(2))
        ..from = dec
        ..amount = 100;
      expect(compareScenario(data(), [monthly], dec, 5).netDiff.map((v) => v.round()), [-100, -100, -100, 0, 0]);
      final yearly = extra(invest: true, every: 12, until: dec.add(12))
        ..from = dec
        ..amount = 100;
      expect(compareScenario(data(), [yearly], dec, 14).netDiff.map((v) => v.round()).where((v) => v != 0), [-100, -100]);
    });

    test('financiamento apagado: o ajuste não faz nada', () {
      final d = data()..debts.clear();
      expect(compareScenario(d, [extra()], dec, 13).netDiff.every((v) => v == 0), isTrue);
    });
  });
}
