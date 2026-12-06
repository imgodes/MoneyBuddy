import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:money_buddy/logic/agenda.dart';
import 'package:money_buddy/logic/finance.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/utils/month.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  AppData data() => AppData(
        cards: [CreditCard(id: 'nu', name: 'Nubank', closingDay: 3, dueDay: 10, color: 0)],
        incomes: [Income(id: 's', description: 'Salário', amount: 5000, startMonth: YearMonth(2026, 1), payDay: 5)],
        expenses: [
          Expense(id: 'a', description: 'Aluguel', group: ExpenseGroup.fixed, categoryId: 'c', amount: 2000,
              date: DateTime(2026, 1, 15), recurring: true),
          Expense(id: 'n', description: 'Streaming', group: ExpenseGroup.fixed, categoryId: 'c', amount: 50,
              date: DateTime(2026, 1, 20), recurring: true, cardId: 'nu'),
          Expense(id: 'm', description: 'Mercado', group: ExpenseGroup.variable, categoryId: 'c', amount: 300,
              date: DateTime(2026, 12, 2)),
          Expense(id: 'b', description: 'Curso no boleto', group: ExpenseGroup.variable, categoryId: 'c', amount: 100,
              date: DateTime(2026, 11, 25), installments: 3),
        ],
        debts: [Debt(id: 'd', name: 'Carro', monthlyPayment: 900, totalInstallments: 24, firstMonth: YearMonth(2026, 1), dueDay: 28)],
      );

  test('lista contas, fatura, dívida e receita com o dia certo', () {
    final items = dueItems(FinanceCalculator(data()), YearMonth(2026, 12));
    expect(items.map((i) => '${i.date.day} ${i.title} ${i.amount}').toList(), [
      '5 Salário 5000.0',
      '10 Fatura Nubank 50.0',
      '15 Aluguel 2000.0',
      '25 Curso no boleto 100.0',
      '28 Carro 900.0',
    ]);
    // Compra variável à vista não é "vencimento".
    expect(items.any((i) => i.title == 'Mercado'), isFalse);
  });

  test('status: atrasado, vence hoje, pago', () {
    final d = data();
    final calc = FinanceCalculator(d);
    final ym = YearMonth(2026, 12);
    final today = DateTime(2026, 12, 15, 10);
    final byTitle = {for (final i in dueItems(calc, ym)) i.title: i};
    expect(byTitle['Fatura Nubank']!.statusOn(today), DueStatus.overdue);
    expect(byTitle['Aluguel']!.statusOn(today), DueStatus.today);
    expect(byTitle['Carro']!.statusOn(today), DueStatus.upcoming);

    d.cards.first.paidMonths.add(ym.key);
    final after = {for (final i in dueItems(FinanceCalculator(d), ym)) i.title: i};
    expect(after['Fatura Nubank']!.statusOn(today), DueStatus.paid);
  });

  test('próximos vencimentos: em aberto até 7 dias, incluindo atrasados', () {
    final up = upcomingBills(FinanceCalculator(data()), DateTime(2026, 12, 22));
    expect(up.map((i) => i.title).toList(), ['Fatura Nubank', 'Aluguel', 'Curso no boleto', 'Carro']);
    final up2 = upcomingBills(FinanceCalculator(data()), DateTime(2026, 12, 30), days: 12);
    expect(up2.any((i) => i.isIncome), isFalse);
    expect(up2.where((i) => i.date.month == 1).map((i) => i.title), ['Fatura Nubank']);
  });

  test('dia de vencimento é limitado ao fim do mês', () {
    final d = data()..debts.first.dueDay = 31;
    final feb = dueItems(FinanceCalculator(d), YearMonth(2026, 2)).firstWhere((i) => i.title == 'Carro');
    expect(feb.date, DateTime(2026, 2, 28));
  });
}
