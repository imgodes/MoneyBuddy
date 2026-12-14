import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/logic/finance.dart';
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

  final dec = YearMonth(2026, 12);

  Investment tesouro() => Investment(id: 't', name: 'Tesouro', type: 'Tesouro Direto', expectedAnnualRate: 0, startMonth: dec);

  test('vários aportes no mesmo mês somam no total do mês', () {
    final inv = tesouro()
      ..addDeposit(Contribution(id: 'a', date: DateTime(2026, 12, 2), amount: 1012.50))
      ..addDeposit(Contribution(id: 'b', date: DateTime(2026, 12, 14), amount: 500));
    expect(inv.contributions, {'2026-12': closeTo(1512.50, 0.001)});
    expect(inv.depositsIn(dec).map((d) => d.id), ['a', 'b']);
    expect(performanceOf(inv, dec).invested, closeTo(1512.50, 0.001));
    expect(FinanceCalculator(AppData(investments: [inv])).investActual(dec), closeTo(1512.50, 0.001));

    inv.removeDeposit('a');
    expect(inv.contributions, {'2026-12': 500.0});
    inv.updateDeposit('b', date: DateTime(2027, 1, 3));
    expect(inv.contributions, {'2027-01': 500.0});
  });

  test('backup guarda cada aporte com a data; formato antigo (total por mês) continua lendo', () {
    final inv = tesouro()
      ..addDeposit(Contribution(id: 'a', date: DateTime(2026, 12, 2), amount: 1000))
      ..addDeposit(Contribution(id: 'b', date: DateTime(2026, 12, 14), amount: 250));
    final json = jsonDecode(jsonEncode(inv.toJson())) as Map<String, dynamic>;
    // Totais continuam no arquivo para versões antigas do app.
    expect(json['contributions'], {'2026-12': 1250.0});
    final back = Investment.fromJson(json);
    expect(back.deposits.map((d) => (d.date.day, d.amount)), [(2, 1000.0), (14, 250.0)]);

    final legacy = Investment.fromJson({
      'id': 'x',
      'name': 'Antigo',
      'type': 'Outros',
      'expectedAnnualRate': 0.1,
      'startMonth': '2026-10',
      'contributions': {'2026-10': 300, '2026-11': 400},
    });
    expect(legacy.contributions, {'2026-10': 300.0, '2026-11': 400.0});
    expect(legacy.deposits.first.date, DateTime(2026, 10, 1));
  });

  testWidgets('tela do investimento registra dois aportes no mesmo mês', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.load();
    final now = YearMonth.now();
    final inv = Investment(id: 't', name: 'Tesouro', type: 'Tesouro Direto', expectedAnnualRate: 0.12, startMonth: now);
    state.upsertInvestment(inv);

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: state,
      child: const MaterialApp(home: InvestmentDetailScreen(id: 't')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Nenhum aporte em ${now.label}.'), findsOneWidget);

    for (final v in ['1012,50', '500']) {
      await tester.tap(find.text('Registrar aporte'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Valor'), v);
      await tester.tap(find.text('Salvar'));
      await tester.pumpAndSettle();
    }
    expect(inv.depositsIn(now).map((d) => d.amount), [1012.50, 500.0]);
    expect(inv.contributions[now.key], closeTo(1512.50, 0.001));

    // Excluir o primeiro deixa só o segundo.
    await tester.tap(find.byTooltip('Excluir aporte').first);
    await tester.pumpAndSettle();
    expect(inv.contributions[now.key], 500);
    expect(tester.takeException(), isNull);
  });
}
