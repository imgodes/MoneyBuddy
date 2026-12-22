import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/logic/scenario.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/projection_screen.dart';
import 'package:money_buddy/screens/simulator_screen.dart';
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
    s.setOpeningBalance(ym, 5000);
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

    expect(find.textContaining('Se tudo seguir como está'), findsNothing);
    expect(find.textContaining('Em ${monthYear(ym.add(23))} você termina com'), findsOneWidget);
    expect(find.text('Quando o orçamento alivia'), findsOneWidget);
    expect(find.text('Dívida quitada: Empréstimo pessoal'), findsOneWidget);
    expect(find.text('Libera R\$\u00a0600,00/mês'), findsOneWidget);
    expect(find.textContaining('o mês fecha no vermelho'), findsOneWidget);
    expect(find.textContaining('Deixar como está', findRichText: true), findsOneWidget);
    expect(find.text('Sai + aportes'), findsOneWidget);
    expect(find.text('Ver os 24 meses'), findsOneWidget);

    await tap(tester, find.text('5 anos').first);
    expect(find.textContaining('Em ${monthYear(ym.add(59))} você termina com'), findsOneWidget);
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
    expect(find.textContaining('Deixar como está', findRichText: true), findsNothing);
    expect(find.textContaining('No cenário, '), findsOneWidget);
    expect(find.text('Mudança no cenário'), findsOneWidget);
    // 10% de R\$ 4.000 a partir do mês que vem: o mês atual não muda.
    expect(find.text('+R\$\u00a0400,00'), findsNWidgets(11));
    expect(find.text('—'), findsOneWidget);
    expect(s.data.incomes.single.amount, 4000, reason: 'o cenário não altera os dados');

    await tap(tester, find.text('Limpar'));
    expect(s.scenario, isEmpty);
    expect(find.textContaining('Deixar como está', findRichText: true), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  /// As linhas do gráfico que tem a série [has]: nome → valor em cada mês.
  Map<String, List<double>> lines(WidgetTester tester, String has) => {
    for (final x in tester
        .widgetList<GrowthChart>(find.byType(GrowthChart))
        .singleWhere((c) => c.series.any((x) => x.name == has))
        .series)
      x.name: [for (final p in x.spots) p.y],
  };

  testWidgets('"Receita extra" entra uma vez só, no mês da data', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1800));

    await tap(tester, find.text('Receita extra'));
    await tap(tester, find.text('Adicionar'));
    expect(s.scenario, isEmpty, reason: 'sem valor não adiciona');
    await tester.enterText(find.widgetWithText(TextFormField, 'Descrição (opcional)'), 'PLR');
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor que você vai receber'), '1500');

    // Dia 20 no calendário, que abre no mês que vem.
    await tap(tester, find.text('Quando cai na conta'));
    await tap(tester, find.text('20'));
    await tap(tester, find.text('OK'));
    expect(
      find.text('Receita em ${ym.add(1).shortLabel}: R\$\u00a04.000,00 → R\$\u00a05.500,00, só nesse mês.'),
      findsOneWidget,
    );
    await tap(tester, find.text('Adicionar'));

    final date = ym.add(1).dateWithDay(20);
    expect((s.scenario.single as ExtraIncome).date, date);
    expect(find.text('PLR'), findsOneWidget);
    expect(find.text('+ R\$\u00a01.500,00 em ${DateFormat('dd/MM/yyyy').format(date)}'), findsOneWidget);
    expect(lines(tester, 'Receita')['Receita'], [4000, 5500, ...List.filled(22, 4000)]);
    expect(lines(tester, 'Receita')['Sobras']!.take(3), [-400, 1100, -400]);
    expect(s.data.incomes, hasLength(1), reason: 'o cenário não altera os dados');

    // Editar abre com o que foi informado.
    await tap(tester, find.text('PLR'));
    expect(find.text('1500,00'), findsOneWidget);
    await tap(tester, find.text('Cancelar'));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('gráfico dos investimentos: aportado e bruto mudam com o simulador', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1800));

    final base = lines(tester, 'Total bruto');
    expect(base.keys, ['Total aportado', 'Total bruto']);
    expect(base['Total aportado']!.last, 10000 + 24 * 800);
    expect(base['Total bruto']!.last, greaterThan(base['Total aportado']!.last));

    final extra = ExtraInvestment('x', amount: 100, from: ym, annualRate: 0.10);
    s.upsertAdjustment(extra);
    await tester.pumpAndSettle();
    final sim = lines(tester, 'Total bruto');
    expect(sim['Total aportado']!.last, closeTo(base['Total aportado']!.last + 2400, 1e-6));
    expect(sim['Total bruto']!.last, greaterThan(base['Total bruto']!.last + 2400));
    expect(find.textContaining('no total bruto, comparado à projeção atual'), findsOneWidget);

    // Desligado, volta ao que era.
    s.toggleAdjustment(extra, false);
    await tester.pumpAndSettle();
    expect(lines(tester, 'Total bruto'), base);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('gráfico mês a mês: valores de cada mês, sem acumular, já com o cenário', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1800));

    // Salário 4.000, aluguel 3.000, aporte 800 e o empréstimo de 600 até o 4º mês.
    final base = lines(tester, 'Receita');
    expect(base.keys, ['Receita', 'Gastos', 'Investimentos', 'Sobras']);
    expect(base['Receita'], List.filled(24, 4000));
    expect(base['Gastos'], [...List.filled(4, 3600), ...List.filled(20, 3000)]);
    expect(base['Investimentos'], List.filled(24, 800));
    expect(base['Sobras'], [...List.filled(4, -400), ...List.filled(20, 200)]);
    expect(
      find.text(
        'Mês com mais folga: ${monthYear(ym.add(4))}, sobram R\$\u00a0200,00. '
        'Mais apertado: ${monthYear(ym)}, faltam R\$\u00a0400,00.',
      ),
      findsOneWidget,
    );

    // Parcela nova em dois meses e aporte extra a partir do 6º.
    s.upsertAdjustment(NewInstallment('n', description: 'Celular', amount: 250, count: 2, from: ym.add(1)));
    s.upsertAdjustment(ExtraInvestment('x', amount: 100, from: ym.add(5)));
    await tester.pumpAndSettle();
    final sim = lines(tester, 'Receita');
    expect(sim['Gastos']!.take(5), [3600, 3850, 3850, 3600, 3000]);
    expect(sim['Investimentos']!.sublist(4, 7), [800, 900, 900]);
    expect(sim['Sobras']!.take(6), [-400, -650, -650, -400, 200, 100]);

    // O período escolhido junto do gráfico vale para a tela toda.
    await tap(tester, find.text('10 anos').last);
    expect(lines(tester, 'Receita')['Sobras'], hasLength(120));
    expect(find.textContaining('No cenário, ${monthYear(ym.add(119))} termina com'), findsOneWidget);
    expect(find.textContaining('Em ${monthYear(ym.add(119))}: '), findsOneWidget);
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
