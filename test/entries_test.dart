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

  final today = DateUtils.dateOnly(DateTime.now());
  final ym = YearMonth.now();

  Expense variable(String id, String desc, String cat, double amount, {DateTime? date}) =>
      Expense(id: id, description: desc, group: ExpenseGroup.variable, categoryId: cat, amount: amount, date: date ?? today);

  /// Dados fictícios: duas compras "PADARIA" e uma "LOJA X" sem categoria; uma "PADARIA" antiga já em Mercado.
  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.data = AppData(
      categories: [
        Category(id: 'merc', name: 'Mercado', group: ExpenseGroup.variable, color: 0xFF8E6BBF, monthlyBudget: 500),
        Category(id: 'lazer', name: 'Lazer', group: ExpenseGroup.variable, color: 0xFFE08A3C, monthlyBudget: 100),
        Category(id: 'casa', name: 'Casa', group: ExpenseGroup.fixed, color: 0xFF2E6B5E, monthlyBudget: 2000),
      ],
      incomes: [Income(id: 'sal', description: 'Salário', amount: 4000, startMonth: ym.add(-2), payDay: 5)],
      expenses: [
        variable('old', 'PADARIA', 'merc', 20, date: ym.add(-1).dateWithDay(10)),
        variable('p1', 'PADARIA', Expense.uncategorized, 18),
        variable('p2', 'PADARIA', Expense.uncategorized, 22),
        variable('lx', 'LOJA X', Expense.uncategorized, 60),
        variable('cin', 'Cinema', 'lazer', 150),
        Expense(
          id: 'alu',
          description: 'Aluguel',
          group: ExpenseGroup.fixed,
          categoryId: 'casa',
          amount: 1500,
          date: today,
          recurring: true,
        ),
      ],
    );
    s.setMonth(ym);
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, {Size size = const Size(1300, 1400)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: const MaterialApp(home: Scaffold(body: EntriesScreen())),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('restoreCategories desfaz a categorização', () async {
    final s = await state();
    final p1 = s.data.expenses.firstWhere((e) => e.id == 'p1');
    final before = {p1: (p1.categoryId, p1.group)};
    s.categorize([p1], s.data.categories.firstWhere((c) => c.id == 'casa'));
    expect((p1.categoryId, p1.group), ('casa', ExpenseGroup.fixed));
    s.restoreCategories(before);
    expect((p1.categoryId, p1.group), (Expense.uncategorized, ExpenseGroup.variable));
  });

  testWidgets('sem categoria: sugestão em um clique leva as iguais junto e dá para desfazer', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s);

    expect(find.text('3 compras sem categoria · R\$ 100,00'), findsOneWidget);
    // A "PADARIA" antiga está em Mercado: vira sugestão nas duas novas.
    expect(find.text('Mercado · sugestão'), findsNWidgets(2));
    await tester.tap(find.text('Mercado · sugestão').first);
    await tester.pumpAndSettle();
    expect(s.data.expenses.where((e) => e.description == 'PADARIA').map((e) => e.categoryId).toSet(), {'merc'});
    expect(find.text('PADARIA: em Mercado (e mais 1 igual)'), findsOneWidget);
    expect(find.text('1 compra sem categoria · R\$ 60,00'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Desfazer'));
    await tester.pumpAndSettle();
    expect(s.data.expenses.where((e) => e.id == 'p1' || e.id == 'p2').map((e) => e.categoryId).toSet(), {Expense.uncategorized});
    expect(find.text('3 compras sem categoria · R\$ 100,00'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });

  testWidgets('cartões das abas, estouro, busca e "Onde foi o dinheiro"', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s);

    expect(find.text('Gastos variáveis'), findsOneWidget);
    expect(find.text('de R\$ 600,00 · restam R\$ 350,00'), findsOneWidget); // 250 de 600
    expect(find.text('Estourou R\$ 50,00'), findsOneWidget); // Lazer: 150 de 100
    expect(find.text('Onde foi o dinheiro'), findsOneWidget);
    expect(find.textContaining('estourou', findRichText: true), findsWidgets);

    await tester.enterText(find.byType(TextField), 'cine');
    await tester.pumpAndSettle();
    expect(find.text('Cinema'), findsOneWidget);
    expect(find.text('LOJA X'), findsNothing);
    await tester.enterText(find.byType(TextField), '60,00');
    await tester.pumpAndSettle();
    expect(find.text('LOJA X'), findsOneWidget);
    expect(find.text('Cinema'), findsNothing);
    await tester.tap(find.byTooltip('Limpar busca'));
    await tester.pumpAndSettle();
    expect(find.text('Cinema'), findsOneWidget);

    // Fechar a categoria e reabrir pelo painel.
    await tester.tap(find.byIcon(Icons.expand_less));
    await tester.pumpAndSettle();
    expect(find.text('Cinema'), findsNothing);
    expect(s.data.expenses.firstWhere((e) => e.id == 'lx').categoryId, Expense.uncategorized);
    await tester.tap(find.textContaining('Lazer', findRichText: true).last);
    await tester.pumpAndSettle();
    expect(find.text('Cinema'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });

  testWidgets('gastos fixos: situação e marcar como pago', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s);

    await tester.tap(find.text('Gastos fixos'));
    await tester.pumpAndSettle();
    expect(find.text('Aluguel'), findsOneWidget);
    expect(find.text('Vence hoje'), findsOneWidget);
    expect(find.text('Dia ${today.day}'), findsOneWidget);
    await tester.tap(find.byTooltip('Marcar como pago'));
    await tester.pumpAndSettle();
    expect(s.data.expenses.firstWhere((e) => e.id == 'alu').paidMonths, contains(ym.key));
    expect(find.text('Pago'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });

  testWidgets('receitas: recebi e desfazer; o que vem por aí', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s);

    await tester.tap(find.text('Receitas'));
    await tester.pumpAndSettle();
    expect(find.text('Salário'), findsOneWidget);
    expect(find.text('Falta receber R\$ 4.000,00.'), findsOneWidget);
    expect(find.text('O que vem por aí'), findsOneWidget);
    expect(find.text(ym.add(1).label), findsOneWidget);

    await tester.tap(find.text('Já recebi'));
    await tester.pumpAndSettle();
    expect(s.data.incomes.single.receivedMonths, contains(ym.key));
    expect(find.text('Tudo recebido: R\$ 4.000,00.'), findsOneWidget);
    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(s.data.incomes.single.receivedMonths, isEmpty);
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });

  testWidgets('cabe em janelas menores', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in const [Size(900, 1200), Size(600, 1200), Size(400, 1200)]) {
      await tester.pumpWidget(const SizedBox());
      final s = await state();
      await open(tester, s, size: size);
      expect(tester.takeException(), isNull, reason: 'tamanho $size');
      await tester.tap(find.text('Gastos fixos'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'fixos $size');
      await tester.tap(find.text('Receitas'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'receitas $size');
    }
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });
}
