import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/entries_screen.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  final today = DateTime.now();
  final ym = YearMonth.now();

  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.upsertCategory(Category(id: 'lazer', name: 'Lazer', group: ExpenseGroup.variable, color: 0xFF42A5F5));
    s.addExpenses([
      Expense(
        id: 'solto',
        description: 'LOJA IMPORTADA',
        group: ExpenseGroup.variable,
        categoryId: Expense.uncategorized,
        amount: 50,
        date: today,
      ),
      Expense(
        id: 'parcelado',
        description: 'Fone de ouvido',
        group: ExpenseGroup.variable,
        categoryId: 'lazer',
        amount: 100,
        date: today,
        installments: 5,
      ),
      Expense(id: 'cinema', description: 'Cinema', group: ExpenseGroup.variable, categoryId: 'lazer', amount: 40, date: today),
    ]);
    return s;
  }

  test('exclui vários e desfaz', () async {
    final s = await state();
    final undo = s.deleteExpenses(['solto', 'parcelado']);
    expect(s.data.expenses.map((e) => e.id), ['cinema']);
    expect(undo(), isTrue);
    expect(s.data.expenses.map((e) => e.id), ['solto', 'parcelado', 'cinema']);
  });

  test('não desfaz se os dados mudaram depois da exclusão', () async {
    final s = await state();
    final undo = s.deleteExpenses(['solto']);
    s.upsertCategory(Category(id: 'nova', name: 'Nova', group: ExpenseGroup.variable, color: 0));
    expect(undo(), isFalse);
    expect(s.data.expenses.any((e) => e.id == 'solto'), isFalse);
    expect(s.data.categories.any((c) => c.id == 'nova'), isTrue);
  });

  test('excluir a compra de um plano desfaz a compra e os resgates da caixinha', () async {
    final s = await state();
    final box = Investment(
      id: 'cx',
      name: 'Caixinha',
      type: 'CDB',
      expectedAnnualRate: 0.1,
      initialAmount: 2000,
      startMonth: ym.add(-3),
    );
    s.upsertInvestment(box);
    final plan = PurchasePlan(id: 'p', name: 'Notebook', amount: 1200, date: today, installments: 3, savingsId: 'cx');
    s.upsertPlan(plan);
    s.buyPlan(plan, date: today, total: 1200, installments: 3, savingsUsed: 600);
    expect(plan.bought, isTrue);
    expect(box.withdrawals, isNotEmpty);

    final undo = s.deleteExpenses([plan.expenseId!]);
    expect(plan.bought, isFalse);
    expect(box.withdrawals, isEmpty);
    expect(s.data.expenses.any((e) => e.description == 'Notebook'), isFalse);

    expect(undo(), isTrue);
    final restored = s.data.plans.singleWhere((p) => p.id == 'p');
    expect(restored.bought, isTrue);
    expect(s.data.investments.singleWhere((i) => i.id == 'cx').withdrawals, isNotEmpty);
  });

  testWidgets('seleciona vários lançamentos (com e sem categoria), exclui e desfaz', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await state();

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: const MaterialApp(home: Scaffold(body: EntriesScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gastos variáveis'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Selecionar'));
    await tester.pumpAndSettle();
    expect(find.text('Selecione os lançamentos'), findsOneWidget);

    // Um sem categoria e um categorizado.
    await tester.tap(find.text('LOJA IMPORTADA'));
    await tester.ensureVisible(find.text('Fone de ouvido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fone de ouvido'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 selecionados'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Excluir'));
    await tester.pumpAndSettle();
    expect(find.text('Excluir 2 lançamentos?'), findsOneWidget);
    expect(find.textContaining('todas as parcelas saem'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Excluir').last);
    await tester.pumpAndSettle();

    expect(s.data.expenses.map((e) => e.id), ['cinema']);
    expect(find.text('LOJA IMPORTADA'), findsNothing);
    expect(find.text('Selecionar'), findsOneWidget); // saiu do modo de seleção

    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(s.data.expenses.length, 3);
    expect(find.text('LOJA IMPORTADA'), findsOneWidget);
  });

  testWidgets('marcar a categoria seleciona todos os lançamentos dela', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await state();

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: const MaterialApp(home: Scaffold(body: EntriesScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gastos variáveis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selecionar'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byTooltip('Selecionar todos de Lazer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Selecionar todos de Lazer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 selecionados'), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.text('Selecionar'), findsOneWidget);
    expect(s.data.expenses.length, 3);
  });

  testWidgets('muda a categoria de vários de uma vez e desfaz', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await state();
    s.upsertCategory(Category(id: 'destino', name: 'Destino', group: ExpenseGroup.variable, color: 0));
    final before = {for (final e in s.data.expenses) e.id: e.categoryId};
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: s,
      child: const MaterialApp(home: Scaffold(body: EntriesScreen())),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gastos variáveis'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Selecionar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('LOJA IMPORTADA'));
    await tester.ensureVisible(find.text('Fone de ouvido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fone de ouvido'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mudar categoria'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Destino').last);
    await tester.pumpAndSettle();
    expect(s.data.expenses.where((e) => e.categoryId == 'destino'), hasLength(2));
    expect(find.text('2 lançamentos foram para Destino'), findsOneWidget);
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect({for (final e in s.data.expenses) e.id: e.categoryId}, before);
    await tester.pump(const Duration(seconds: 1));
  });
}
