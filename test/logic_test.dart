import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:money_buddy/logic/billing.dart';
import 'package:money_buddy/logic/finance.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/utils/month.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final nubank = CreditCard(id: 'c1', name: 'Nubank', closingDay: 3, dueDay: 10, color: 0);
  // Fecha 25, vence 5 do mês seguinte.
  final itau = CreditCard(id: 'c2', name: 'Itaú', closingDay: 25, dueDay: 5, color: 0);

  group('chargeMonth', () {
    test('sem cartão: mês da compra', () {
      expect(chargeMonth(DateTime(2026, 12, 5), null), YearMonth(2026, 12));
    });

    test('cartão: compra antes do fechamento vence no mesmo mês', () {
      expect(chargeMonth(DateTime(2026, 12, 1), nubank), YearMonth(2026, 12));
    });

    test('cartão: compra no/após fechamento vai para o mês seguinte', () {
      expect(chargeMonth(DateTime(2026, 12, 3), nubank), YearMonth(2027, 1));
      expect(chargeMonth(DateTime(2026, 12, 20), nubank), YearMonth(2027, 1));
    });

    test('vencimento menor que fechamento: vence no mês seguinte ao fechamento', () {
      expect(chargeMonth(DateTime(2026, 12, 10), itau), YearMonth(2027, 1));
      expect(chargeMonth(DateTime(2026, 12, 26), itau), YearMonth(2027, 2));
    });

    test('fechamento dia 31 em fevereiro é limitado ao último dia', () {
      final c = CreditCard(id: 'x', name: 'x', closingDay: 31, dueDay: 8, color: 0);
      expect(chargeMonth(DateTime(2027, 2, 27), c), YearMonth(2027, 3));
      expect(chargeMonth(DateTime(2027, 2, 28), c), YearMonth(2027, 4));
    });
  });

  group('parcelas', () {
    final e = Expense(
      id: 'e',
      description: 'TV',
      group: ExpenseGroup.variable,
      categoryId: 'cat',
      amount: 300,
      date: DateTime(2026, 12, 20),
      cardId: 'c1',
      installments: 10,
    );

    test('parcela 1 no mês da fatura e última 9 meses depois', () {
      expect(occurrenceIn(e, YearMonth(2026, 12), nubank), isNull);
      final first = occurrenceIn(e, YearMonth(2027, 1), nubank)!;
      expect(first.installmentLabel, '1/10');
      expect(first.remainingAfter, 9);
      expect(occurrenceIn(e, YearMonth(2027, 10), nubank)!.installmentLabel, '10/10');
      expect(occurrenceIn(e, YearMonth(2027, 11), nubank), isNull);
    });

    test('"estou na parcela 3" gera compra cuja parcela 3 cai no mês informado', () {
      for (final card in [null, nubank, itau]) {
        final d = purchaseDateForCurrentInstallment(ym: YearMonth(2026, 12), current: 3, day: 15, card: card);
        final x = Expense(
          id: 'x',
          description: 'x',
          group: ExpenseGroup.variable,
          categoryId: 'c',
          amount: 1,
          date: d,
          cardId: card?.id,
          installments: 10,
        );
        expect(occurrenceIn(x, YearMonth(2026, 12), card)!.installment, 3, reason: card?.name ?? 'sem cartão');
      }
    });

    test('recorrente com fim', () {
      final r = Expense(
        id: 'r',
        description: 'Aluguel',
        group: ExpenseGroup.fixed,
        categoryId: 'c',
        amount: 2000,
        date: DateTime(2026, 1, 5),
        recurring: true,
        endMonth: YearMonth(2026, 6),
        overrides: {'2026-03': 2100},
      );
      expect(occurrenceIn(r, YearMonth(2026, 3), null)!.amount, 2100);
      expect(occurrenceIn(r, YearMonth(2026, 6), null)!.amount, 2000);
      expect(occurrenceIn(r, YearMonth(2026, 7), null), isNull);
    });
  });

  group('dívidas', () {
    final d = Debt(id: 'd', name: 'Carro', monthlyPayment: 1000, totalInstallments: 48, firstMonth: YearMonth(2025, 1));
    test('quanto falta', () {
      expect(d.installmentAt(YearMonth(2026, 12)), 24);
      expect(d.remainingCount(YearMonth(2026, 12)), 24);
      expect(d.remainingBalance(YearMonth(2026, 12)), 24000);
      expect(d.lastMonth, YearMonth(2028, 12));
    });
  });

  group('investimentos', () {
    test('taxa mensal equivalente', () {
      expect(monthlyRate(0.1268), closeTo(0.01, 0.0001));
    });

    test('valor futuro sem juros = soma dos aportes', () {
      expect(futureValue(initial: 1000, monthlyContribution: 100, annualRate: 0, months: 12), 2200);
    });

    test('valor futuro com juros', () {
      // 1% a.m., 12 meses, aporte de 100: FV = 1000*1.01^12 + 100*((1.01^12-1)/0.01)
      final fv = futureValue(initial: 1000, monthlyContribution: 100, annualRate: 0.126825, months: 12);
      expect(fv, closeTo(1126.83 + 1268.25, 1));
    });

    test('aporte necessário atinge a meta', () {
      final pmt = requiredMonthlyContribution(target: 1000000, initial: 10000, annualRate: 0.06, months: 300);
      expect(futureValue(initial: 10000, monthlyContribution: pmt, annualRate: 0.06, months: 300), closeTo(1000000, 0.01));
      expect(presentValueAnnuity(1000, 0, 12), 12000);
    });

    test('rendimento a partir de extratos', () {
      final inv = Investment(
        id: 'i',
        name: 'CDB',
        type: 'Renda fixa',
        expectedAnnualRate: 0.1,
        initialAmount: 10000,
        startMonth: YearMonth(2026, 10),
        contributions: {'2026-11': 1000},
        balances: {'2026-10': 10100, '2026-11': 11200},
      );
      final p = performanceOf(inv, YearMonth(2026, 11));
      expect(p.invested, 11000);
      expect(p.currentValue, 11200);
      expect(p.gain, 200);
      expect(p.lastMonthYield, closeTo(100, 0.001));
    });
  });

  test('resumo mensal e projeção', () {
    final data = AppData(
      categories: [Category(id: 'm', name: 'Mercado', group: ExpenseGroup.variable, color: 0, monthlyBudget: 1000)],
      cards: [nubank],
      incomes: [Income(id: 's', description: 'Salário', amount: 5000, startMonth: YearMonth(2026, 1))],
      expenses: [
        Expense(
          id: 'e',
          description: 'Compra grande',
          group: ExpenseGroup.variable,
          categoryId: 'm',
          amount: 1500,
          date: DateTime(2026, 12, 1),
          cardId: 'c1',
        ),
      ],
      debts: [Debt(id: 'd', name: 'Empréstimo', monthlyPayment: 500, totalInstallments: 2, firstMonth: YearMonth(2026, 12))],
    );
    final calc = FinanceCalculator(data);
    final s = calc.month(YearMonth(2026, 12));
    expect(s.variable.actual, 1500);
    expect(s.variable.budget, 1000);
    expect(s.balanceExpected, 5000 - 1500 - 500);

    final rows = calc.projection(YearMonth(2026, 12), 3);
    expect(rows.map((r) => r.net).toList(), [3000, 3500, 4000]);
    expect(calc.endingEvents(YearMonth(2026, 12), 3).single.month, YearMonth(2027, 1));
  });

  test('projeção separa o total aportado do rendimento e os gastos dos aportes', () {
    final jan = YearMonth(2027, 1);
    final data = AppData(
      incomes: [Income(id: 's', description: 'Salário', amount: 3000, startMonth: jan)],
      debts: [Debt(id: 'd', name: 'Empréstimo', monthlyPayment: 500, totalInstallments: 2, firstMonth: jan)],
      investments: [
        Investment(
          id: 'i',
          name: 'Reserva',
          type: 'CDB',
          expectedAnnualRate: 0.12,
          plannedMonthlyContribution: 200,
          initialAmount: 1000,
          startMonth: YearMonth(2026, 12),
          withdrawals: {'2027-03': 300},
        ),
      ],
    );
    final rows = FinanceCalculator(data, today: jan).projection(jan, 3);
    expect(rows.map((r) => r.contributed).toList(), [1200, 1400, 1300]);
    expect(rows.map((r) => r.spending).toList(), [500, 500, 0]);
    // O resgate entra na conta (e na sobra), mas não é receita.
    expect(rows.map((r) => r.revenue).toList(), [3000, 3000, 3000]);
    expect(rows.map((r) => r.income).toList(), [3000, 3000, 3300]);
    expect(rows.map((r) => r.net).toList(), [2300, 2300, 3100]);
    expect(rows.map((r) => r.outflow).toList(), [700, 700, 200]);
    // Um mês de rendimento sobre os R\$ 1.000 iniciais.
    expect(rows.first.invested - rows.first.contributed, closeTo(1000 * monthlyRate(0.12), 1e-9));
    expect(rows.last.invested, greaterThan(rows.last.contributed));
  });

  test('saldo da conta no início do mês: informado e carregado para os meses seguintes', () {
    final data = AppData(
      incomes: [Income(id: 's', description: 'Salário', amount: 5000, startMonth: YearMonth(2026, 12))],
      expenses: [
        Expense(
          id: 'a',
          description: 'Aluguel',
          group: ExpenseGroup.fixed,
          categoryId: '',
          amount: 1000,
          date: DateTime(2026, 12, 8),
          recurring: true,
        ),
      ],
      openingBalances: {'2026-12': 3.6},
    );
    final calc = FinanceCalculator(data);
    expect(calc.openingBalance(YearMonth(2026, 11)), isNull);
    expect(calc.openingBalance(YearMonth(2026, 12)), 3.6);
    expect(calc.openingBalance(YearMonth(2027, 1)), closeTo(4003.6, 1e-9));
    expect(calc.openingBalance(YearMonth(2027, 2)), closeTo(8003.6, 1e-9));

    // Um saldo informado mais recente substitui o calculado.
    data.openingBalances['2027-02'] = 100;
    expect(calc.openingBalance(YearMonth(2027, 3)), closeTo(4100, 1e-9));

    final back = AppData.fromJson(data.toJson());
    expect(back.openingBalances, {'2026-12': 3.6, '2027-02': 100.0});
    expect(AppData.fromJson({}).openingBalances, isEmpty);
  });
}
