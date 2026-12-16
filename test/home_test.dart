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

    expect(find.text('Olá! Este é o seu mês até aqui'), findsOneWidget);
    expect(find.textContaining('Livre para gastar até'), findsOneWidget);
    expect(find.text('2 coisas para resolver'), findsOneWidget);
    expect(find.text('Vence hoje'), findsOneWidget);
    expect(find.text('1 lançamento sem categoria'), findsOneWidget);

    await tester.tap(find.text('Paguei'));
    await tester.pumpAndSettle();
    final aluguel = s.data.expenses.firstWhere((e) => e.id == 'alu');
    expect(aluguel.paidMonths, contains(ym.key));
    expect(find.text('Marcado como pago'), findsOneWidget);
    expect(find.text('1 coisa para resolver'), findsOneWidget);

    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(aluguel.paidMonths, isNot(contains(ym.key)));
    expect(find.text('Paguei'), findsOneWidget);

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
        expect(find.text('Planejamento'), findsOneWidget);
        expect(find.text('Novo lançamento'), findsOneWidget);
      } else {
        expect(find.byTooltip('Novo lançamento'), findsOneWidget);
      }
    }
    // Na janela estreita, o diálogo rápido abre como painel de baixo.
    await tester.tap(find.byTooltip('Novo lançamento'));
    await tester.pumpAndSettle();
    expect(find.text('Como você pagou'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
