import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  /// Dados fictícios: duas categorias variáveis (Lazer mais usada que Mercado) e um cartão.
  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.updateFirstSteps(tipsOff: true); // e os balões do tour
    final today = DateTime.now();
    s.data = AppData(
      categories: [
        Category(id: 'merc', name: 'Mercado', group: ExpenseGroup.variable, color: 0xFF8E6BBF),
        Category(id: 'laz', name: 'Lazer', group: ExpenseGroup.variable, color: 0xFFE08A3C),
        Category(id: 'casa', name: 'Casa', group: ExpenseGroup.fixed, color: 0xFF2E6B5E),
      ],
      cards: [CreditCard(id: 'cc', name: 'Cartão Roxo', closingDay: 3, dueDay: 10, color: 0xFF8E6BBF)],
      expenses: [
        for (final (id, cat) in [('a', 'laz'), ('b', 'laz'), ('c', 'merc')])
          Expense(id: id, description: 'Antigo $id', group: ExpenseGroup.variable, categoryId: cat, amount: 10, date: today),
      ],
    );
    s.setMonth(YearMonth.now());
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, {String kind = 'Gasto'}) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    s.updateFirstSteps(tipsOff: true); // sem balões do tour
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: s),
          ChangeNotifierProvider(create: (_) => UpdateService()),
        ],
        child: const MoneyBuddyApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Novo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, kind));
    await tester.pumpAndSettle();
  }

  // O Início fica atrás do diálogo e também mostra categorias e cartões: as buscas olham só o diálogo.
  Finder inDialog(Finder f) => find.descendant(of: find.byType(Dialog), matching: f);
  Finder text(String t) => inDialog(find.text(t));
  Finder field(String label) => inDialog(find.widgetWithText(TextFormField, label));

  testWidgets('gasto parcelado no cartão: valor total vira valor da parcela', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s);

    // A categoria mais usada vem primeiro e as fixas não aparecem.
    expect(tester.getTopLeft(text('Lazer')).dx, lessThan(tester.getTopLeft(text('Mercado')).dx));
    expect(text('Casa'), findsNothing);

    await tester.enterText(field('Valor'), '300');
    await tester.enterText(field('Descrição'), 'Tênis');
    await tester.tap(text('Mercado'));
    await tester.tap(text('Cartão Roxo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Entra na fatura Cartão Roxo que vence em'), findsOneWidget);
    expect(text('À vista'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Mais parcelas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais parcelas'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mais parcelas'));
    await tester.pumpAndSettle();
    expect(text('3x'), findsOneWidget);
    expect(find.textContaining('3 parcelas de R\$ 100,00'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Salvar'));
    await tester.pumpAndSettle();
    expect(text('Como você pagou'), findsNothing);
    final e = s.data.expenses.firstWhere((e) => e.description == 'Tênis');
    expect(e.amount, 100);
    expect(e.installments, 3);
    expect(e.cardId, 'cc');
    expect(e.categoryId, 'merc');
    expect(e.group, ExpenseGroup.variable);
    expect(e.date, DateUtils.dateOnly(DateTime.now()));
  });

  testWidgets('receita única no dia escolhido; campos obrigatórios', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s);

    await tester.tap(text('Receita'));
    await tester.pumpAndSettle();
    expect(text('Como você pagou'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Salvar'));
    await tester.pumpAndSettle();
    expect(text('Informe um valor'), findsOneWidget);
    expect(text('Obrigatório'), findsOneWidget);
    expect(s.data.incomes, isEmpty);

    await tester.enterText(field('Valor'), '850,50');
    await tester.enterText(field('Descrição'), 'Trabalho extra');
    await tester.tap(text('Ontem'));
    await tester.tap(find.widgetWithText(FilledButton, 'Salvar'));
    await tester.pumpAndSettle();
    final yesterday = DateTime.now().subtract(const Duration(days: 1));
    final i = s.data.incomes.single;
    expect(i.description, 'Trabalho extra');
    expect(i.amount, 850.5);
    expect(i.recurring, isFalse);
    expect(i.startMonth, YearMonth.fromDate(yesterday));
    expect(i.payDay, yesterday.day);
  });

  testWidgets('"Salvar e adicionar outro" mantém o diálogo; "Mais opções" leva o que foi digitado', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s);

    await tester.enterText(field('Valor'), '25');
    await tester.enterText(field('Descrição'), 'Padaria');
    await tester.tap(text('Salvar e adicionar outro'));
    await tester.pumpAndSettle();
    expect(s.data.expenses.where((e) => e.description == 'Padaria'), hasLength(1));
    expect(find.text('Salvo: Padaria'), findsOneWidget);
    expect(text('Como você pagou'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Padaria'), findsNothing);

    await tester.enterText(field('Valor'), '1200');
    await tester.enterText(field('Descrição'), 'Escola');
    await tester.tap(text('Mais opções'));
    await tester.pumpAndSettle();
    expect(find.text('Novo gasto'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Escola'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '1200,00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
