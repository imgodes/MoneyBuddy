import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/projection_screen.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  final ym = YearMonth.now();

  /// Dados fictícios: salário de R$ 4.000, aluguel de R$ 3.000, um empréstimo de R$ 600 que acaba em 3 meses
  /// e um aporte de R$ 800. Até o empréstimo acabar, o mês fecha no vermelho.
  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.data = AppData(
      incomes: [Income(id: 'sal', description: 'Salário', amount: 4000, startMonth: ym.add(-12))],
      expenses: [
        Expense(
          id: 'alu',
          description: 'Aluguel',
          group: ExpenseGroup.fixed,
          categoryId: Expense.uncategorized,
          amount: 3000,
          date: ym.add(-12).dateWithDay(10),
          recurring: true,
        ),
      ],
      debts: [Debt(id: 'emp', name: 'Empréstimo pessoal', monthlyPayment: 600, totalInstallments: 8, firstMonth: ym.add(-4))],
      investments: [
        Investment(
          id: 'res',
          name: 'Reserva',
          type: 'Tesouro Selic',
          expectedAnnualRate: 0.11,
          plannedMonthlyContribution: 800,
          initialAmount: 10000,
          startMonth: ym.add(-6),
        ),
      ],
    );
    s.updateSettings(currentCash: 5000);
    s.setMonth(ym);
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: const MaterialApp(home: Scaffold(body: ProjectionScreen())),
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

  String monthYear(YearMonth m) => DateFormat("MMMM 'de' y", 'pt_BR').format(m.firstDay);

  testWidgets('projeção, alívios, meses no vermelho e horizonte', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1800));

    expect(find.text('Se tudo seguir como está, em ${monthYear(ym.add(23))} você terá'), findsOneWidget);
    expect(find.text('Quando o orçamento alivia'), findsOneWidget);
    expect(find.text('Dívida quitada: Empréstimo pessoal'), findsOneWidget);
    expect(find.text('Libera R\$\u00a0600,00/mês'), findsOneWidget);
    expect(find.textContaining('o mês fecha no vermelho'), findsOneWidget);
    expect(find.text('Deixar como está'), findsOneWidget);
    expect(find.text('Sai + aportes'), findsOneWidget);
    expect(find.text('Ver os 24 meses'), findsOneWidget);
    expect(find.textContaining('Em conta hoje: R\$'), findsOneWidget);

    await tap(tester, find.text('5 anos'));
    expect(find.text('Se tudo seguir como está, em ${monthYear(ym.add(59))} você terá'), findsOneWidget);
    expect(find.text('Ver os 60 meses'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"E se...?" mostra o efeito do cenário na tabela', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1800));

    await tap(tester, find.text('Mudar salário'));
    await tap(tester, find.text('Adicionar'));
    expect(s.scenario, hasLength(1));
    expect(find.text('Aumento de salário'), findsOneWidget);
    expect(find.text('Deixar como está'), findsNothing);
    expect(find.textContaining('No cenário, '), findsOneWidget);
    expect(find.textContaining('no cenário'), findsWidgets);
    expect(s.data.incomes.single.amount, 4000, reason: 'o cenário não altera os dados');

    await tap(tester, find.text('Limpar'));
    expect(s.scenario, isEmpty);
    expect(find.text('Deixar como está'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"Quanto vou ter em 10 anos?" recalcula ao mudar os valores', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1800));

    expect(find.text('Quanto vou ter em 10 anos?'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Começo com'), '0');
    await tester.enterText(find.widgetWithText(TextField, 'Guardo por mês'), '100');
    await tester.enterText(find.widgetWithText(TextField, 'Rende ao ano'), '0');
    await tester.pumpAndSettle();
    expect(find.text('R\$\u00a012.000,00'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('cabe em janelas estreitas', (tester) async {
    addTearDown(tester.view.reset);
    for (final w in [900.0, 600.0, 400.0]) {
      final s = await state();
      await open(tester, s, Size(w, 3000));
      expect(tester.takeException(), isNull, reason: 'largura $w');
      expect(find.text('Quando o orçamento alivia'), findsOneWidget);
    }
    await tester.pump(const Duration(seconds: 1));
  });
}
