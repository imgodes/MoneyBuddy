import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/logic/finance.dart';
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

  final now = YearMonth.now();

  /// Dados fictícios: salário de 5.000 e aluguel de 1.500, saldo inicial informado no mês passado.
  AppData data() => AppData(
    categories: [Category(id: 'casa', name: 'Casa', group: ExpenseGroup.fixed, color: 0xFF2E6B5E, monthlyBudget: 1500)],
    incomes: [Income(id: 'sal', description: 'Salário', amount: 5000, startMonth: now.add(-1), payDay: 5)],
    expenses: [
      Expense(
        id: 'alu',
        description: 'Aluguel',
        group: ExpenseGroup.fixed,
        categoryId: 'casa',
        amount: 1500,
        date: now.add(-1).dateWithDay(10),
        recurring: true,
      ),
    ],
    openingBalances: {now.add(-1).key: 1000},
  );

  group('backup antigo com "Saldo em conta hoje"', () {
    test('sem saldo inicial: vira o saldo inicial do mês atual', () {
      final d = AppData.fromJson({
        'settings': {'currentCash': 4200, 'inflationRate': 0.045},
      });
      expect(d.openingBalances, {now.key: 4200});
      expect(jsonEncode(d.toJson()), isNot(contains('currentCash')));
    });

    test('com saldo inicial: o antigo é descartado', () {
      final d = AppData.fromJson({
        'settings': {'currentCash': 4200},
        'openingBalances': {'2026-09': 2900},
      });
      expect(d.openingBalances, {'2026-09': 2900.0});
    });

    test('zero não cria saldo inicial', () {
      expect(
        AppData.fromJson({
          'settings': {'currentCash': 0},
        }).openingBalances,
        isEmpty,
      );
    });
  });

  test('saldo calculado pelo mês anterior e projeção partindo do saldo inicial', () {
    final calc = FinanceCalculator(data());
    // Mês passado (encerrado): 1.000 + 5.000 de salário − 1.500 de aluguel = 4.500.
    expect(calc.calculatedOpening(now), 4500);
    expect(calc.openingBalance(now), 4500);
    expect(calc.calculatedOpening(now.add(-1)), isNull);

    // O fim do mês atual na projeção é o mesmo "Fim do mês previsto" do Início.
    final first = calc.projection(now, 3).first;
    expect(first.cash, closeTo(calc.openingBalance(now)! + calc.month(now).balanceExpected, 0.001));
  });

  testWidgets('informar saldo inicial diferente do calculado avisa a diferença, com desfazer', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.updateFirstSteps(tipsOff: true); // e os balões do tour
    s.data = data();
    s.updateFirstSteps(done: true);
    s.setMonth(now);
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

    expect(find.text('Calculado do mês anterior'), findsOneWidget);
    await tester.tap(find.text('Saldo inicial'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Calculado por '), findsOneWidget);
    expect(find.text('Usar o calculado'), findsNothing);

    await tester.enterText(find.byType(TextFormField), '4.550,00');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(s.data.openingBalances[now.key], 4550);
    expect(find.textContaining('O calculado era R\$\u00a04.500,00. A diferença de R\$\u00a050,00'), findsOneWidget);
    expect(find.text('Informado por você'), findsOneWidget);

    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(s.data.openingBalances.containsKey(now.key), isFalse);

    // Informado e igual ao calculado: sem aviso. Depois, "Usar o calculado" remove o informado.
    s.setOpeningBalance(now, 4500);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saldo inicial'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar o calculado'));
    await tester.pumpAndSettle();
    expect(s.data.openingBalances.containsKey(now.key), isFalse);
    expect(find.textContaining('O calculado era'), findsNothing);
    await tester.pump(const Duration(seconds: 10));
  });
}
