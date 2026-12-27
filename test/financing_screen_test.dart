import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/logic/financing.dart';
import 'package:money_buddy/logic/scenario.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/amortization_charts.dart';
import 'package:money_buddy/screens/debts_screen.dart';
import 'package:money_buddy/screens/projection_screen.dart';
import 'package:money_buddy/screens/scenario_tab.dart';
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

  /// Dados fictícios: um apartamento na parcela 12 de 360, no SAC.
  Debt home() => Debt(
    id: 'casa',
    name: 'Apartamento',
    creditor: 'Banco Exemplo',
    monthlyPayment: 2322.36,
    totalInstallments: 360,
    firstMonth: ym.add(-11),
    financing: Financing(principal: 200000, system: AmortizationSystem.sac, rate: 0.115),
  );

  Future<AppState> state([List<Debt> debts = const []]) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.data = AppData(
      incomes: [Income(id: 'sal', description: 'Salário', amount: 10000, startMonth: ym.add(-30), payDay: 5)],
      debts: [...debts],
    );
    s.setMonth(ym);
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, Widget child, {Size size = const Size(1300, 1400)}) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(value: s, child: MaterialApp(home: Scaffold(body: child))),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('cadastra um financiamento SAC com saldo do banco', (tester) async {
    final s = await state();
    await open(tester, s, const DebtsScreen());
    await tap(tester, find.text('Adicionar dívida'));
    await tap(tester, find.text('Financiamento'));
    expect(field('Valor da parcela mensal'), findsNothing);

    await tester.enterText(field('Nome'), 'Apartamento');
    await tester.enterText(field('Valor financiado'), '0');
    await tap(tester, find.text('Salvar'));
    expect(find.text('Informe um valor'), findsOneWidget);
    expect(s.data.debts, isEmpty);

    await tester.enterText(field('Valor financiado'), '200.000,00');
    await tap(tester, find.text('SAC: parcela cai'));
    await tester.enterText(field('Taxa de juros'), '11,5');
    await tester.enterText(field('Total de parcelas'), '360');
    await tester.enterText(field('Em qual parcela está em ${ym.label}?'), '12');
    await tester.pumpAndSettle();
    expect(find.textContaining('Parcela de ${ym.shortLabel}: R\$ 2.322,36, com R\$ 1.766,81 de juros.'), findsOneWidget);
    expect(find.textContaining('Juros no contrato todo: R\$ 328.960,11.'), findsOneWidget);

    await tester.enterText(field('Saldo devedor no banco (opcional)'), '150000');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Salvar'));
    final d = s.data.debts.single;
    expect(d.financing!.system, AmortizationSystem.sac);
    expect(d.financing!.rate, closeTo(0.115, 1e-9));
    expect(d.financing!.balance, 150000);
    expect(d.firstMonth, ym.add(-11));
    expect(d.monthlyPayment, d.plannedFor(ym));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('cartão mostra saldo devedor, juros da parcela e a tabela no mês', (tester) async {
    final s = await state([home()]);
    await open(tester, s, const DebtsScreen());
    expect(find.text('R\$ 193.333,33'), findsNWidgets(2)); // cartão e resumo
    expect(find.text('Falta pagar'), findsOneWidget);
    expect(find.text('Parcelas que faltam, com juros'), findsOneWidget);
    expect(find.text('Saldo devedor'), findsOneWidget);
    expect(find.text('saldo devedor'), findsOneWidget);
    expect(find.textContaining('SAC, 11,5% a.a.'), findsOneWidget);
    expect(find.text('Desta parcela, R\$ 1.766,81 são juros e R\$ 555,56 abatem a dívida'), findsOneWidget);
    expect(find.text('E se eu adiantar?'), findsNothing);

    await tap(tester, find.text('Ver parcelas'));
    expect(find.text(ym.shortLabel), findsWidgets);
    expect(find.text('R\$ 2.322,36'), findsWidgets);
    expect(find.text('No contrato todo: R\$ 328.960,11 de juros'), findsOneWidget);
    await tap(tester, find.text('Fechar'));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('editar a dívida mantém o contrato e trocar para parcela fixa tira', (tester) async {
    final s = await state([home()]);
    await open(tester, s, const DebtsScreen());
    await tap(tester, find.text('Editar'));
    expect(find.text('11,5'), findsOneWidget);
    await tap(tester, find.text('Salvar'));
    expect(s.data.debts.single.financing!.toJson(), home().financing!.toJson());
    await tap(tester, find.text('Editar'));
    await tap(tester, find.text('Parcela fixa'));
    await tester.enterText(field('Valor da parcela mensal'), '900');
    await tap(tester, find.text('Salvar'));
    expect(s.data.debts.single.financing, isNull);
    expect(s.data.debts.single.plannedFor(ym), 900);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('amortizar ou investir: compara e guarda a opção escolhida, sem mudar a dívida', (tester) async {
    final s = await state([home()]);
    await open(tester, s, const DebtsScreen());
    await tap(tester, find.text('Amortizar ou investir?'));
    expect(find.text('Informe o valor para comparar as duas opções.'), findsOneWidget);
    await tester.enterText(field('Quanto você tem'), '20000');
    await tester.pumpAndSettle();
    expect(find.text('Acaba em ${ym.add(312).shortLabel}, 36 parcelas antes.'), findsOneWidget);
    expect(find.textContaining('de juros que você deixa de pagar'), findsOneWidget);

    await tap(tester, find.text('Reduzir a parcela'));
    expect(find.textContaining('A parcela seguinte cai de R\$ 2.317,30 para'), findsOneWidget);

    await tap(tester, find.text('Investir'));
    await tap(tester, find.text('Adicionar'));
    final a = s.scenario.single as Amortization;
    expect(a.invest, isTrue);
    expect(a.goal, AmortizeGoal.payment);
    expect(a.amount, 20000);
    expect(a.taxRate, closeTo(0.15, 1e-9));
    expect(s.data.debts.single.toJson(), home().toJson());
    expect(find.textContaining('Simulação guardada em Futuro'), findsOneWidget);

    // Abre de novo a mesma simulação.
    await tap(tester, find.text('Amortizar ou investir?'));
    await tap(tester, find.text('Amortizar'));
    await tap(tester, find.text('Salvar'));
    expect((s.scenario.single as Amortization).invest, isFalse);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('E se...?: sem financiamento, ensina a cadastrar; com ele, mostra o ajuste', (tester) async {
    final empty = await state();
    Widget choices() => SingleChildScrollView(child: ScenarioChoices(today: ym));
    await open(tester, empty, choices());
    await tap(tester, find.text('Amortizar ou investir'));
    expect(find.text('Cadastre o financiamento'), findsOneWidget);
    await tap(tester, find.text('Cadastrar'));
    expect(field('Valor financiado'), findsOneWidget);
    await tap(tester, find.text('Cancelar'));

    await tester.pumpWidget(const SizedBox());
    final s = await state([home()]);
    await open(tester, s, choices());
    expect(find.text('Adiantar parcelas'), findsNothing);
    await tap(tester, find.text('Amortizar ou investir'));
    await tester.enterText(field('Quanto você tem'), '20000');
    await tester.pumpAndSettle();
    await tap(tester, find.text('Adicionar'));
    expect(find.text('Amortizar Apartamento'), findsOneWidget);
    expect(find.textContaining('acaba em ${ym.add(312).shortLabel}'), findsOneWidget);
    // Apagar o financiamento não quebra a tela.
    s.deleteDebt('casa');
    await tester.pumpAndSettle();
    expect(find.text('O financiamento não está mais em Dívidas'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Futuro: amortizar mostra os quatro gráficos e conta a queda da dívida', (tester) async {
    for (final width in [1300.0, 400.0]) {
      await tester.pumpWidget(const SizedBox());
      final s = await state([home()]);
      await open(tester, s, const ProjectionScreen(), size: Size(width, 1000));
      final charts = find.descendant(of: find.byType(AmortizationCharts), matching: find.byType(GrowthChart));
      expect(charts, findsNothing);

      final a = Amortization('x', targetId: 'casa', targetName: 'Apartamento', amount: 20000, from: ym);
      s.upsertAdjustment(a);
      await tester.pumpAndSettle();
      expect(charts, findsNWidgets(4));
      expect(find.text('Sem amortização extra'), findsNWidgets(2));
      expect(find.text('Com amortização extra'), findsNWidgets(2));
      expect(find.text('Composição das parcelas (360)'), findsOneWidget);
      expect(find.text('Composição das parcelas (324)'), findsOneWidget);
      // Mesma escala nos quatro.
      final all = tester.widgetList<GrowthChart>(charts);
      expect(all.map((c) => (c.maxX, c.maxY)).toSet(), hasLength(1));
      expect(find.textContaining('de saldo devedor. Somando tudo, +R\$'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'largura $width');

      // Desligado, ou investindo em vez de amortizar, não há o que comparar nas parcelas.
      s.upsertAdjustment(a..enabled = false);
      await tester.pumpAndSettle();
      expect(charts, findsNothing);
      s.upsertAdjustment(a
        ..enabled = true
        ..invest = true);
      await tester.pumpAndSettle();
      expect(charts, findsNothing);
      expect(find.textContaining('saldo devedor.'), findsNothing);
    }
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('cabe em janela estreita', (tester) async {
    for (final width in [900.0, 400.0]) {
      await tester.pumpWidget(const SizedBox());
      final s = await state([home()]);
      await open(tester, s, const DebtsScreen(), size: Size(width, 1000));
      await tap(tester, find.text('Ver parcelas'));
      await tap(tester, find.text('Fechar'));
      await tap(tester, find.text('Amortizar ou investir?'));
      await tester.enterText(field('Quanto você tem'), '20000');
      await tester.pumpAndSettle();
      await tap(tester, find.text('Cancelar'));
      await tap(tester, find.text('Editar'));
      expect(tester.takeException(), isNull, reason: 'largura $width');
      await tap(tester, find.text('Cancelar'));
    }
    await tester.pump(const Duration(seconds: 1));
  });
}
