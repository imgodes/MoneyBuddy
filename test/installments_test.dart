import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/logic/finance.dart';
import 'package:money_buddy/logic/installments.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/dashboard_cards.dart';
import 'package:money_buddy/utils/month.dart';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  final jan = YearMonth(2027, 1);

  AppData data() => AppData(
        categories: [Category(id: 'casa', name: 'Casa', group: ExpenseGroup.variable, color: 0)],
        // Fecha dia 3, vence dia 10: compra em 15/12/2026 vence em janeiro.
        cards: [CreditCard(id: 'nu', name: 'Nubank', closingDay: 3, dueDay: 10, color: 0)],
        incomes: [Income(id: 'i', description: 'Salário', amount: 5000, startMonth: YearMonth(2026, 1))],
        expenses: [
          Expense(
            id: 'tv',
            description: 'TV',
            group: ExpenseGroup.variable,
            categoryId: 'casa',
            amount: 300,
            date: DateTime(2026, 12, 15),
            cardId: 'nu',
            installments: 3,
          ),
          Expense(
            id: 'sofa',
            description: 'Sofá',
            group: ExpenseGroup.variable,
            categoryId: 'casa',
            amount: 200,
            date: DateTime(2026, 11, 5),
            installments: 10,
          ),
          // À vista e recorrente não são parcelas.
          Expense(
            id: 'mercado',
            description: 'Mercado',
            group: ExpenseGroup.variable,
            categoryId: 'casa',
            amount: 800,
            date: DateTime(2027, 1, 5),
          ),
          Expense(
            id: 'aluguel',
            description: 'Aluguel',
            group: ExpenseGroup.fixed,
            categoryId: 'casa',
            amount: 1500,
            date: DateTime(2026, 1, 5),
            recurring: true,
          ),
        ],
        debts: [
          Debt(id: 'd', name: 'Empréstimo', creditor: 'Banco', monthlyPayment: 500, totalInstallments: 2, firstMonth: jan),
        ],
      );

  test('parcelas do mês, peso na renda e quando acabam', () {
    final calc = FinanceCalculator(data(), today: jan);
    final s = calc.installmentSummary(jan);

    expect(s.count, 3);
    expect(s.total, 1000);
    expect(s.purchases, 500);
    expect(s.debts, 500);
    expect(s.ofIncome, closeTo(0.2, 1e-9));

    // Ordenadas pelo mês em que acabam.
    expect([for (final i in s.items) i.name], ['Empréstimo', 'TV', 'Sofá']);
    final debt = s.items[0], tv = s.items[1], sofa = s.items[2];
    expect((debt.current, debt.total, debt.lastMonth), (1, 2, YearMonth(2027, 2)));
    expect(debt.remainingAmount, 500);
    expect((tv.current, tv.total, tv.lastMonth, tv.detail), (1, 3, YearMonth(2027, 3), 'Nubank'));
    expect(tv.remainingAmount, 600);
    expect((sofa.current, sofa.lastMonth, sofa.detail), (3, YearMonth(2027, 8), 'Casa'));
    expect(sofa.remaining, 7);
    expect(s.remainingAmount, 500 + 600 + 1400);
    expect(s.lastMonth, YearMonth(2027, 8));
  });

  test('linha do tempo mostra as parcelas acabando', () {
    final calc = FinanceCalculator(data(), today: jan);
    final t = calc.installmentTimeline(jan, 9);
    expect([for (final m in t) m.total], [1000, 1000, 500, 200, 200, 200, 200, 200, 0]);
    expect(t[1].debts, 500);
    expect(t[2].debts, 0);
  });

  testWidgets('cards do resumo mostram orçamento e parcelas', (tester) async {
    tester.view.physicalSize = const Size(700, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final calc = FinanceCalculator(data(), today: jan);
    final s = calc.installmentSummary(jan);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(children: [
            BudgetSummaryCard(summary: calc.month(jan)),
            InstallmentsCard(summary: s, timeline: calc.installmentTimeline(jan, 8)),
          ]),
        ),
      ),
    ));

    expect(find.text('Resumo do orçamento'), findsOneWidget);
    expect(find.textContaining('Entradas do mês'), findsOneWidget);
    expect(find.text('Quando cada uma acaba'), findsOneWidget);
    expect(find.text('Empréstimo'), findsOneWidget);
    expect(find.text('TV'), findsOneWidget);
    expect(find.text('Sofá'), findsOneWidget);
    expect(find.text('20,00%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('orçamento por categoria mostra o maior peso e os estouros', (tester) async {
    tester.view.physicalSize = const Size(900, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final d = data();
    // Casa: orçado 1.000; em janeiro tem TV 300 + sofá 200 + mercado 800 = 1.300 (estoura 300).
    d.categories.single.monthlyBudget = 1000;
    d.categories.add(Category(id: 'lazer', name: 'Lazer', group: ExpenseGroup.variable, color: 0, monthlyBudget: 150));
    final calc = FinanceCalculator(d, today: jan);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: CategoryBudgetCard(summary: calc.month(jan)))),
    ));

    expect(find.text('Orçamento por categoria'), findsOneWidget);
    expect(find.text('Dívidas'), findsOneWidget);
    expect(find.textContaining('300,00 acima'), findsOneWidget);
    expect(find.textContaining('Mais estourada'), findsOneWidget);
    expect(find.text('Lazer'), findsOneWidget);
    await tester.tap(find.text('Estouros'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
