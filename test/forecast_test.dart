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

  final dec = YearMonth(2026, 12);
  AppData data() => AppData(
    categories: [
      Category(id: 'lazer', name: 'Lazer', group: ExpenseGroup.variable, color: 0xFF42A5F5, monthlyBudget: 300),
      Category(id: 'mercado', name: 'Mercado', group: ExpenseGroup.variable, color: 0xFFFFA726, monthlyBudget: 500),
    ],
    incomes: [Income(id: 's', description: 'Salário', amount: 2000, startMonth: YearMonth(2026, 1))],
    expenses: [
      Expense(
        id: 'm1',
        description: 'Feira',
        group: ExpenseGroup.variable,
        categoryId: 'mercado',
        amount: 450,
        date: DateTime(2026, 11, 5),
      ),
      Expense(
        id: 'm2',
        description: 'Feira',
        group: ExpenseGroup.variable,
        categoryId: 'mercado',
        amount: 600,
        date: DateTime(2026, 12, 5),
      ),
    ],
    investments: [
      Investment(
        id: 'i',
        name: 'Reserva',
        type: 'CDB',
        expectedAnnualRate: 0.1,
        plannedMonthlyContribution: 200,
        startMonth: YearMonth(2026, 1),
      ),
    ],
  );

  test('mês em aberto conta o orçado não gasto e o aporte que falta', () {
    final m = FinanceCalculator(data(), today: dec).month(dec);
    expect(m.closed, isFalse);
    expect(m.unspentLines.map((l) => (l.category.name, l.unspent)), [('Lazer', 300.0)]); // Mercado já passou do orçado
    expect(m.investPending, 200);
    expect(m.pending, 500);
    expect(m.balanceActual, 2000 - 600);
    expect(m.balanceExpected, 2000 - 600 - 500);
  });

  test('dívida paga com outro valor: o previsto usa o valor pago, no mês e na projeção', () {
    MonthSummary month(double? paid, [YearMonth? ym]) {
      final d = data()
        ..debts.add(
          Debt(
            id: 'emp',
            name: 'Empréstimo',
            creditor: 'Banco Exemplo',
            monthlyPayment: 420,
            totalInstallments: 12,
            firstMonth: YearMonth(2026, 10),
            paidAmounts: {dec.key: ?paid},
          ),
        );
      final calc = FinanceCalculator(d, today: dec);
      final rows = calc.projection(dec, 2);
      expect(rows.first.net, closeTo(calc.month(dec).balanceExpected, 0.001));
      expect(rows.first.debts, paid ?? 420);
      expect(rows.last.debts, 420); // só o mês informado muda
      return calc.month(ym ?? dec);
    }

    const semDivida = 2000 - 600 - 500;
    expect(month(null).balanceExpected, semDivida - 420); // sem marcar nada, vale a parcela
    expect(month(500).balanceExpected, semDivida - 500);
    expect(month(300).balanceExpected, semDivida - 300);
    // O que ainda falta sair é só o orçado não gasto e o aporte: a dívida já está no real.
    for (final paid in [null, 500.0, 300.0]) {
      expect(month(paid).pending, closeTo(500, 0.001));
    }
    expect(month(500, dec.add(1)).debtActual, 420);
  });

  test('mês que já acabou: previsto igual ao real', () {
    final m = FinanceCalculator(data(), today: dec).month(YearMonth(2026, 11));
    expect(m.closed, isTrue);
    expect(m.pending, 0);
    expect(m.unspentLines, isEmpty);
    expect(m.balanceExpected, m.balanceActual);
    expect(m.variable.lines.firstWhere((l) => l.category.id == 'lazer').expected, 0);
  });

  testWidgets('card explica o que falta e "Não vou gastar mais" tira só deste mês', (tester) async {
    tester.view.physicalSize = const Size(1400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.updateFirstSteps(tipsOff: true); // e os balões do tour
    s.data = data()..openingBalances[YearMonth.now().key] = 100;
    // Os dados de exemplo são de dezembro de 2026; o teste usa o mês atual.
    final ym = YearMonth.now();
    for (final e in s.data.expenses) {
      e.date = DateTime(ym.year, ym.month, 5);
    }
    s.data.expenses.removeWhere((e) => e.id == 'm1');
    s.setMonth(ym);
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

    // Livre para gastar = saldo inicial (100) + entradas (2.000) − previsto sair (600 + 300 + 200),
    // igual ao "Fim do mês previsto".
    final livre = find.ancestor(of: find.textContaining('Livre para gastar'), matching: find.byType(Card)).first;
    expect(find.descendant(of: livre, matching: find.text('R\$ 1.000,00')), findsOneWidget);
    expect(find.text('Fim do mês previsto: R\$ 1.000,00'), findsOneWidget);

    expect(find.textContaining('falta sair R\$ 500,00'), findsOneWidget);
    await tester.tap(find.textContaining('falta sair R\$ 500,00'));
    await tester.pumpAndSettle();
    expect(find.text('O que ainda falta sair em ${ym.name}'), findsOneWidget);
    expect(find.text('Lazer'), findsWidgets);
    expect(find.text('Investimentos'), findsWidgets);

    await tester.tap(find.text('Não vou gastar mais'));
    await tester.pumpAndSettle();
    final lazer = s.data.categories.firstWhere((c) => c.id == 'lazer');
    expect(lazer.budgetFor(ym), 0);
    expect(lazer.budgetFor(ym.add(1)), 300); // só neste mês
    expect(find.text('Não vou gastar mais'), findsNothing);
    expect(s.calc.month(ym).pending, 200); // sobra só o aporte

    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('falta sair R\$ 200,00'), findsOneWidget);

    // "Na conta agora" também abre a explicação.
    await tester.tap(find.text('Na conta agora'));
    await tester.pumpAndSettle();
    expect(find.text('O que ainda falta sair em ${ym.name}'), findsOneWidget);
    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();

    // Os dois cards do topo do Início têm a mesma altura.
    Size card(Finder f) => tester.getSize(find.ancestor(of: f, matching: find.byType(Card)).first);
    expect(card(find.textContaining('Livre para gastar')).height, card(find.text('Entrou')).height);
    await tester.pump(const Duration(seconds: 5));
  });
}
