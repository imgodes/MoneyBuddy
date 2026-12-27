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

  /// Dados fictícios no mês atual: salário, aluguel que vence hoje e uma compra sem categoria.
  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.updateFirstSteps(tipsOff: true); // e os balões do tour
    final today = DateTime.now();
    final ym = YearMonth.now();
    s.data = AppData(
      categories: [Category(id: 'casa', name: 'Casa', group: ExpenseGroup.fixed, color: 0xFF2E6B5E, monthlyBudget: 1500)],
      incomes: [Income(id: 'sal', description: 'Salário', amount: 4000, startMonth: ym, payDay: 1)],
      expenses: [
        Expense(
          id: 'alu',
          description: 'Aluguel',
          group: ExpenseGroup.fixed,
          categoryId: 'casa',
          amount: 1200,
          date: DateTime(today.year, today.month, today.day),
          recurring: true,
        ),
        Expense(
          id: 'pad',
          description: 'Padaria',
          group: ExpenseGroup.variable,
          categoryId: 'apagada',
          amount: 30,
          date: DateTime(today.year, today.month, today.day),
        ),
      ],
    );
    s.setMonth(ym);
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, Size size) async {
    tester.view.physicalSize = size;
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
  }

  testWidgets('Início: "Precisa de você" marca como pago, desfaz e leva para categorizar', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    final ym = YearMonth.now();
    await open(tester, s, const Size(1400, 1100));

    expect(find.text('Seu mês até aqui'), findsOneWidget);
    expect(find.textContaining('Livre para gastar até'), findsOneWidget);
    expect(find.textContaining('por dia'), findsNothing);
    expect(find.text('2 para resolver'), findsOneWidget);
    expect(find.textContaining('Vence hoje', findRichText: true), findsOneWidget);
    expect(find.text('1 gasto sem categoria'), findsOneWidget);

    await tester.ensureVisible(find.text('Já paguei'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Já paguei'));
    await tester.pumpAndSettle();
    final aluguel = s.data.expenses.firstWhere((e) => e.id == 'alu');
    expect(aluguel.paidMonths, contains(ym.key));
    expect(find.textContaining('marcada como paga', findRichText: true), findsOneWidget);
    expect(find.text('1 para resolver'), findsOneWidget);

    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(aluguel.paidMonths, isNot(contains(ym.key)));
    expect(find.text('Já paguei'), findsOneWidget);

    await tester.ensureVisible(find.text('Categorizar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categorizar'));
    await tester.pumpAndSettle();
    expect(find.text('Lançamentos'), findsNWidgets(2)); // menu e título da tela
    expect(tester.takeException(), isNull);
  });

  testWidgets('Início e menu cabem na janela larga, média e estreita', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    for (final size in const [Size(1400, 900), Size(1000, 800), Size(700, 1000)]) {
      await open(tester, s, size);
      expect(tester.takeException(), isNull, reason: 'janela $size');
      expect(find.text('Precisa de você'), findsOneWidget);
      if (size.width >= 1200) {
        expect(find.text('Novo'), findsOneWidget);
      } else {
        expect(size.width >= 900 ? find.text('Novo') : find.byTooltip('Novo'), findsOneWidget);
      }
    }
    // Na janela estreita, o diálogo rápido abre como painel de baixo.
    await tester.tap(find.byTooltip('Novo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Gasto'));
    await tester.pumpAndSettle();
    expect(find.text('Como você pagou'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('janela estreita: barra com quatro itens e "Mais" leva às outras telas', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(760, 900));
    final bar = find.byType(NavigationBar);
    for (final label in ['Início', 'Agenda', 'Lançamentos', 'Mais']) {
      expect(find.descendant(of: bar, matching: find.text(label)), findsOneWidget);
    }
    await tester.tap(find.descendant(of: bar, matching: find.text('Mais')));
    await tester.pumpAndSettle();
    expect(find.text('Importar dados'), findsOneWidget);
    expect(find.text('Configurações'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Investimentos'));
    await tester.pumpAndSettle();
    expect(find.text('Comece a acompanhar o que você guarda'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dados de exemplo: a marca continua depois de esconder o aviso', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    s.data.settings.exampleData = true;
    for (final size in const [Size(1400, 900), Size(960, 800), Size(760, 900)]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester, s, size);
      await tester.tap(find.byTooltip('Esconder aviso de dados de exemplo'));
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp('exemplo', caseSensitive: false)), findsWidgets, reason: '$size');
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
