import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/settings_screen.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  final ym = YearMonth.now();

  group('tema e último backup no JSON', () {
    test('backup antigo, sem os campos, abre com o tema do sistema', () {
      final st = Settings.fromJson({'currentCash': 100, 'inflationRate': 0.04});
      expect(st.themeMode, 'system');
      expect(st.lastBackup, isNull);
      expect(Settings.fromJson(null).themeMode, 'system');
      expect(Settings.fromJson({'themeMode': 'qualquer'}).themeMode, 'system');
    });

    test('ida e volta', () {
      final when = DateTime(2026, 12, 1, 10, 30);
      final st = Settings.fromJson(Settings(themeMode: 'dark', lastBackup: when).toJson());
      expect(st.themeMode, 'dark');
      expect(st.lastBackup, when);
    });
  });

  /// Dados fictícios: duas categorias (uma com valor próprio no mês que vem), um cartão com limite e outro sem.
  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.data = AppData(
      categories: [
        Category(
          id: 'casa',
          name: 'Moradia',
          group: ExpenseGroup.fixed,
          color: 0xFF2E6B5E,
          monthlyBudget: 2000,
          budgetOverrides: {ym.add(1).key: 2500},
        ),
        Category(id: 'merc', name: 'Mercado', group: ExpenseGroup.variable, color: 0xFF8E6BBF, monthlyBudget: 800),
      ],
      cards: [
        CreditCard(id: 'a', name: 'Cartão Azul', closingDay: 3, dueDay: 10, color: 0xFF4A78C2),
        CreditCard(id: 'b', name: 'Cartão Verde', closingDay: 5, dueDay: 12, color: 0xFF2E9E6A, spendLimit: 1500),
      ],
      incomes: [Income(id: 'sal', description: 'Salário', amount: 5000, startMonth: ym.add(-12))],
    );
    s.setMonth(ym);
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: s),
          ChangeNotifierProvider(create: (_) => UpdateService()),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Finder budget(String category) => find.descendant(
    of: find.ancestor(of: find.textContaining(category), matching: find.byType(Row)).first,
    matching: find.byType(TextField),
  );

  testWidgets('orçamento editado na lista mantém os meses com valor próprio', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1800));

    expect(find.text('R\$ 2.800,00 por mês'), findsOneWidget);
    expect(find.text('Deixa R\$ 2.200,00 da renda para dívidas e investimentos'), findsOneWidget);
    expect(find.textContaining('valor próprio em 1 mês'), findsOneWidget);

    await tester.enterText(budget('Moradia'), '2100');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final casa = s.data.categories.firstWhere((c) => c.id == 'casa');
    expect(casa.monthlyBudget, 2100);
    expect(casa.budgetOverrides[ym.add(1).key], 2500);

    await tester.enterText(budget('Mercado'), '3500');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Passa a renda em R\$ 600,00'), findsOneWidget);

    // O aviso confirma o que foi salvo e permite desfazer.
    double mercado() => s.data.categories.firstWhere((c) => c.id == 'merc').monthlyBudget;
    expect(find.textContaining('Orçamento de Mercado salvo'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Desfazer'));
    await tester.pumpAndSettle();
    expect(mercado(), 800);

    // Valor inválido não é salvo e fica no campo, com o aviso, até corrigir.
    await tester.enterText(budget('Mercado'), 'abc');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(mercado(), 800);
    expect(find.text('abc'), findsOneWidget);
    expect(find.text('Não salvo: digite só números'), findsOneWidget);
    await tester.enterText(budget('Mercado'), '900');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(mercado(), 900);
    expect(find.text('Não salvo: digite só números'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('cartões, tema e backup', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1800));

    expect(find.text('no vencimento'), findsOneWidget);
    expect(find.text('Compras a partir do dia 3 vão para a fatura seguinte.'), findsOneWidget);
    expect(find.text('Limite de gasto'), findsOneWidget);
    final month = DateFormat('MMMM', 'pt_BR').format(DateTime.now());
    expect(find.text('A fatura de $month usou R\$ 0,00 desse limite.'), findsOneWidget);

    await tap(tester, find.text('Escuro'));
    expect(s.data.settings.themeMode, 'dark');

    expect(find.textContaining('Nenhum backup feito ainda'), findsOneWidget);
    await tap(tester, find.text('Copiar como texto'));
    expect(s.data.settings.lastBackup, isNotNull);
    expect(
      find.textContaining('Último backup: ${DateFormat("d 'de' MMMM 'de' y", 'pt_BR').format(DateTime.now())}'),
      findsOneWidget,
    );

    // Menu lateral leva à seção.
    await tap(tester, find.text('Aparência e dados').first);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('cabe em janelas estreitas, sem o menu lateral', (tester) async {
    addTearDown(tester.view.reset);
    for (final w in [600.0, 400.0]) {
      final s = await state();
      await open(tester, s, Size(w, 2400));
      expect(tester.takeException(), isNull, reason: 'largura $w');
      expect(find.text('Cartões'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 1));
  });
}
