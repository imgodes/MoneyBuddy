import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/plans_screen.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  final ym = YearMonth.now();

  /// Dados fictícios: um notebook sem caixinha, uma viagem com caixinha e um sofá já comprado em 4×.
  Future<AppState> state({bool empty = false}) async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    final sofa = PurchasePlan(id: 'sofa', name: 'Sofá da sala', amount: 2400, date: ym.firstDay, installments: 4);
    s.data = AppData(
      incomes: [Income(id: 'sal', description: 'Salário', amount: 5000, startMonth: ym.add(-12))],
      investments: [
        Investment(
          id: 'cx',
          name: 'Caixinha Viagem',
          type: 'Renda fixa',
          expectedAnnualRate: 0.14,
          plannedMonthlyContribution: 400,
          initialAmount: 1000,
          startMonth: ym.add(-3),
        ),
      ],
      plans: empty
          ? []
          : [
              PurchasePlan(id: 'note', name: 'Notebook novo', amount: 4000, date: ym.add(4).firstDay),
              PurchasePlan(
                id: 'trip',
                name: 'Viagem de férias',
                amount: 6000,
                date: ym.add(8).firstDay,
                installments: 6,
                savingsId: 'cx',
              ),
              sofa,
            ],
    );
    if (!empty) s.buyPlan(sofa, date: ym.firstDay, total: 2400, installments: 4);
    s.setMonth(ym);
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: const MaterialApp(home: Scaffold(body: PlansScreen())),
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

  testWidgets('resumo, etapas e "Posso comprar?" dentro do cartão', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1400));

    expect(find.text('Total dos planos'), findsOneWidget);
    expect(find.text('3 planos ativos'), findsOneWidget);
    expect(find.text('Guardado nas caixinhas'), findsOneWidget);
    final month = DateFormat('MMMM', 'pt_BR').format(ym.firstDay);
    expect(find.text('Pesa no orçamento de $month'), findsOneWidget);
    expect(find.textContaining('Sofá da sala'), findsWidgets);

    // Etapas: o notebook ainda está planejando; o sofá já foi comprado.
    expect(find.text('Planejando'), findsOneWidget);
    expect(find.text('Comprar'), findsNWidgets(2)); // notebook e viagem
    expect(find.text(ym.add(4).shortLabel), findsWidgets);
    expect(find.text('Juntando'), findsOneWidget);
    expect(find.text('Comprou'), findsOneWidget);
    expect(find.text('Desfazer compra'), findsOneWidget);

    // O próximo plano a comprar (notebook) já abre com a comparação.
    expect(find.text('Compare as formas de pagar'), findsOneWidget);
    expect(find.text('Forma de pagamento'), findsOneWidget);
    expect(find.text('Seu plano'), findsOneWidget);
    expect(find.text('Criar caixinha'), findsOneWidget);

    // Abrir a da viagem fecha a do notebook.
    // O primeiro "Posso comprar?" é o título da comparação aberta; o último, o botão da viagem.
    await tap(tester, find.text('Posso comprar?').last);
    expect(find.text('Compare as formas de pagar'), findsOneWidget);
    expect(find.textContaining('Guarde R\$'), findsOneWidget);
    await tap(tester, find.text('Esconder comparação'));
    expect(find.text('Compare as formas de pagar'), findsNothing);
    expect(find.text('Posso comprar?'), findsNWidgets(2));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"Criar caixinha" abre o plano com a caixinha ligada', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1400));
    await tap(tester, find.text('Criar caixinha'));
    expect(find.text('Editar plano'), findsOneWidget);
    expect(find.textContaining('Aporte necessário'), findsOneWidget);
    await tap(tester, find.text('Salvar'));
    final note = s.data.plans.firstWhere((p) => p.id == 'note');
    expect(note.savingsId, isNotNull);
    expect(s.data.investments.map((i) => i.name), contains('Caixinha Notebook novo'));
    expect(find.text('Criar caixinha'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('cabe em janelas estreitas e mostra a tela vazia', (tester) async {
    addTearDown(tester.view.reset);
    for (final w in [900.0, 600.0, 400.0]) {
      final s = await state();
      await open(tester, s, Size(w, 1600));
      expect(tester.takeException(), isNull, reason: 'largura $w');
      expect(find.text('Novo plano de compra'), findsOneWidget);
    }
    final s = await state(empty: true);
    await open(tester, s, const Size(600, 900));
    expect(find.text('Criar plano'), findsOneWidget);
    expect(find.text('Novo plano de compra'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"Usar esta opção" troca o plano depois de confirmar, e desfaz', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1600));
    PurchasePlan note() => s.data.plans.firstWhere((p) => p.id == 'note');
    final before = (note().installments, note().savingsId);

    await tap(tester, find.textContaining(RegExp(r'^Usar( esta opção)?$')).first);
    expect(find.text('Mudar "Notebook novo"?'), findsOneWidget);
    await tap(tester, find.text('Cancelar'));
    expect((note().installments, note().savingsId), before);

    await tap(tester, find.textContaining(RegExp(r'^Usar( esta opção)?$')).first);
    await tap(tester, find.widgetWithText(FilledButton, 'Usar esta opção').last);
    expect((note().installments, note().savingsId), isNot(before));
    await tap(tester, find.widgetWithText(SnackBarAction, 'Desfazer'));
    expect((note().installments, note().savingsId), before);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  test('aplicar opção com e sem caixinha', () async {
    final s = await state();
    PurchasePlan plan(String id) => s.data.plans.firstWhere((p) => p.id == id);

    // Sem caixinha: cria uma com o aporte que o plano pede.
    s.applyPlanOption(plan('note'), installments: 3, useSavings: true);
    expect(plan('note').installments, 3);
    final box = s.data.investments.firstWhere((i) => i.id == plan('note').savingsId);
    expect(box.name, 'Caixinha Notebook novo');
    expect(box.plannedMonthlyContribution, greaterThan(0));

    // Deixar de usar: a caixinha continua nos investimentos, sem aporte planejado.
    final undo = s.applyPlanOption(plan('trip'), installments: 1, useSavings: false);
    expect(plan('trip').savingsId, isNull);
    expect(s.data.investments.firstWhere((i) => i.id == 'cx').plannedMonthlyContribution, 0);
    expect(undo(), isTrue);
    expect(plan('trip').savingsId, 'cx');
  });
}
