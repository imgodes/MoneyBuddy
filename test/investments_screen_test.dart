import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/investments_screen.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  final ym = YearMonth.now();

  /// Dados fictícios: uma reserva com o aporte do mês feito e uma caixinha de plano sem aporte.
  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.data = AppData(
      investments: [
        Investment(
          id: 'res',
          name: 'Reserva',
          type: 'Tesouro Selic',
          expectedAnnualRate: 0.11,
          plannedMonthlyContribution: 800,
          initialAmount: 10000,
          startMonth: ym.add(-6),
          contributions: {ym.key: 800},
          balances: {ym.add(-1).key: 10500},
        ),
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
      plans: [PurchasePlan(id: 'p', name: 'Viagem', amount: 5000, date: ym.add(8).firstDay, savingsId: 'cx')],
    );
    s.setMonth(ym);
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, Size size, {ValueChanged<int>? onNavigate}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(
          home: Scaffold(body: InvestmentsScreen(onNavigate: onNavigate)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String month() => DateFormat('MMMM', 'pt_BR').format(ym.firstDay);

  testWidgets('patrimônio, aporte que falta e registrar aporte', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    int? went;
    await open(tester, s, const Size(1300, 1200), onNavigate: (i) => went = i);

    expect(find.text('Patrimônio investido'), findsOneWidget);
    expect(find.text('Aportes de ${month()}'), findsOneWidget);
    expect(find.text('Falta R\$ 400,00'), findsOneWidget);
    expect(find.text('Caixinha Viagem · para Viagem'), findsOneWidget);
    expect(find.text('Aportou R\$ 800,00'), findsOneWidget);
    expect(find.text('Falta aportar R\$ 400,00'), findsOneWidget);
    expect(find.textContaining('Caixinhas de planos'), findsNothing); // só uma caixinha: aparece pelo nome
    expect(find.bySemanticsLabel(RegExp('Divisão: Reserva')), findsOneWidget);

    await tester.tap(find.text('Plano: Viagem'));
    expect(went, 6);

    await tester.tap(find.text('Registrar aporte'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(s.data.investments.firstWhere((i) => i.id == 'cx').contributions[ym.key], 400);
    expect(find.text('Meta do mês batida'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });

  testWidgets('informar saldos de todos de uma vez', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1200));

    await tester.tap(find.text('Informar saldos'));
    await tester.pumpAndSettle();
    expect(find.text('Saldos no fim de ${ym.label}'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Reserva'), '12000');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    final res = s.data.investments.firstWhere((i) => i.id == 'res');
    expect(res.balances[ym.key], 12000);
    expect(s.data.investments.firstWhere((i) => i.id == 'cx').balances, isEmpty);
    expect(find.text('Tesouro Selic · saldo de ${ym.shortLabel}'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('cabe em janelas menores e mostra estado vazio', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in const [Size(900, 1400), Size(600, 1600), Size(400, 1900)]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester, await state(), size);
      expect(tester.takeException(), isNull, reason: 'tamanho $size');
    }
    await tester.pumpWidget(const SizedBox());
    final empty = await state();
    empty.data = AppData();
    await open(tester, empty, const Size(400, 900));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Nenhum investimento cadastrado'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
