import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:money_buddy/logic/scenario.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/utils/month.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final jan = YearMonth(2027, 1);
  final feb = YearMonth(2027, 2);

  AppData data() => AppData(
        // Orçamento de R$ 1.000 em compras: maior que a parcela da TV, então a parcela "cabe" no orçado.
        categories: [Category(id: 'compras', name: 'Compras', group: ExpenseGroup.variable, color: 0, monthlyBudget: 1000)],
        cards: [CreditCard(id: 'nu', name: 'Nubank', closingDay: 3, dueDay: 10, color: 0)],
        incomes: [Income(id: 'i', description: 'Salário', amount: 5000, startMonth: YearMonth(2026, 1))],
        expenses: [
          Expense(
            id: 'tv',
            description: 'TV',
            group: ExpenseGroup.variable,
            categoryId: 'compras',
            amount: 300,
            date: DateTime(2026, 12, 15),
            cardId: 'nu',
            installments: 3,
          ),
        ],
        debts: [
          Debt(id: 'd', name: 'Empréstimo', monthlyPayment: 500, totalInstallments: 2, firstMonth: jan),
        ],
        openingBalances: {jan.key: 1000},
      );

  List<double> diff(List<Adjustment> adj, {int months = 4}) =>
      [for (final d in compareScenario(data(), adj, jan, months).netDiff) (d * 100).roundToDouble() / 100];

  test('sem ajustes o cenário é igual à projeção atual', () {
    expect(diff([]), [0, 0, 0, 0]);
  });

  test('aumento de salário em reais e em %', () {
    expect(diff([IncomeChange('a', value: 500, from: feb)]), [0, 500, 500, 500]);
    expect(diff([IncomeChange('a', value: 0.1, percent: true, from: feb)]), [0, 500, 500, 500]);
    expect(diff([IncomeChange('a', value: -1000, from: jan)]), [-1000, -1000, -1000, -1000]);
  });

  test('receita extra entra só no mês da data', () {
    final adj = [ExtraIncome('e', description: 'PLR', amount: 1500, date: DateTime(2027, 2, 28))];
    expect(diff(adj), [0, 1500, 0, 0]);
    final c = compareScenario(data(), adj, jan, 4);
    expect(c.scenario.map((r) => r.revenue).toList(), [5000, 6500, 5000, 5000]);
    // Fica em conta, sem virar investimento.
    expect(c.scenario.last.cash - c.base.last.cash, closeTo(1500, 1e-6));
    expect(c.scenario.last.invested, c.base.last.invested);
    // O aumento em % parte do salário, sem contar a receita extra.
    expect(diff([...adj, IncomeChange('a', value: 0.1, percent: true, from: feb)]), [0, 2000, 500, 500]);
  });

  test('nova parcela soma mesmo com orçamento sobrando na categoria', () {
    expect(diff([NewInstallment('n', description: 'Celular', amount: 250, count: 2, from: feb)]), [0, -250, -250, 0]);
  });

  test('investir mais sai da sobra e aumenta o patrimônio', () {
    final c = compareScenario(data(), [ExtraInvestment('x', amount: 200, from: jan, annualRate: 0.12)], jan, 12);
    expect(c.netDiff.every((d) => (d + 200).abs() < 1e-6), isTrue);
    expect(c.scenario.last.cash - c.base.last.cash, closeTo(-2400, 1e-6));
    // O dinheiro não some: vira investimento e ainda rende.
    expect(c.scenario.last.netWorth - c.base.last.netWorth, greaterThan(0));
  });

  test('adiantar parcelas do cartão: paga com desconto agora e libera o fim do parcelamento', () {
    final p = Prepayment('p', targetId: 'tv', isDebt: false, targetName: 'TV', count: 2, parcelValue: 270, from: jan);
    expect(diff([p]), [-540, 300, 300, 0]);
    final c = compareScenario(data(), [p], jan, 4);
    expect(c.scenario.last.cash - c.base.last.cash, closeTo(60, 1e-6));
  });

  test('adiantar parcela de dívida', () {
    final p = Prepayment('p', targetId: 'd', isDebt: true, targetName: 'Empréstimo', count: 5, parcelValue: 450, from: jan);
    // Só sobra 1 parcela depois de janeiro.
    expect(diff([p]), [-450, 500, 0, 0]);
  });

  test('ajuste desligado não muda nada e os dados reais não são alterados', () {
    final d = data();
    final adj = [
      IncomeChange('a', value: 500, from: jan, enabled: false),
      Prepayment('p', targetId: 'tv', isDebt: false, targetName: 'TV', count: 2, parcelValue: 270, from: jan),
    ];
    expect(compareScenario(d, [adj.first], jan, 3).netDiff, [0, 0, 0]);
    compareScenario(d, adj, jan, 3);
    expect(d.expenses.single.installments, 3);
    expect(d.expenses.length, 1);
    expect(d.categories.single.budgetOverrides, isEmpty);
  });
}
