import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/agenda_screen.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  /// Dados fictícios no mês atual: salário ainda não recebido e aluguel que vence hoje.
  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.updateFirstSteps(tipsOff: true); // e os balões do tour
    final today = DateTime.now();
    final ym = YearMonth.now();
    s.data = AppData(
      categories: [Category(id: 'casa', name: 'Casa', group: ExpenseGroup.fixed, color: 0xFF2E6B5E)],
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
    // Na janela estreita a barra só mostra o rótulo da aba selecionada: aí o botão é achado pelo ícone.
    final label = find.text('Agenda');
    await tester.tap(label.evaluate().isNotEmpty ? label.first : find.byIcon(Icons.event_note_outlined).first);
    await tester.pumpAndSettle();
  }

  testWidgets('Agenda: agrupa por urgência, paga com desfazer e filtra por dia', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    final ym = YearMonth.now();
    final today = DateTime.now();
    final aluguel = s.data.expenses.first;
    await open(tester, s, const Size(1400, 1100));

    expect(find.text('Agenda de contas'), findsOneWidget);
    expect(find.text('Ordenada pelo que precisa de atenção primeiro'), findsOneWidget);
    expect(find.textContaining('Hoje, '), findsOneWidget);
    expect(find.text('Vence hoje'), findsOneWidget);
    expect(find.text('A receber'), findsWidgets); // tile do resumo e grupo
    expect(find.text('Receber'), findsOneWidget);

    // Pagar: some de "Pendentes" e o aviso permite desfazer.
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();
    expect(aluguel.paidMonths, contains(ym.key));
    expect(find.text('Pagar'), findsNothing);
    expect(find.text('Pago: Aluguel'), findsOneWidget);
    await tester.tap(find.widgetWithText(SnackBarAction, 'Desfazer'));
    await tester.pumpAndSettle();
    expect(aluguel.paidMonths, isNot(contains(ym.key)));
    expect(find.text('Pagar'), findsOneWidget);

    // Em "Tudo", o que já foi pago aparece em "Pago e recebido" com "Desfazer".
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();
    // O aviso com "Desfazer" some sozinho, sem precisar clicar.
    expect(find.text('Pago: Aluguel'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Pago: Aluguel'), findsNothing);
    await tester.tap(find.text('Tudo'));
    await tester.pumpAndSettle();
    expect(find.text('Pago e recebido'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Desfazer'));
    await tester.pumpAndSettle();
    expect(aluguel.paidMonths, isNot(contains(ym.key)));
    expect(find.text('Pago e recebido'), findsNothing);

    // Tocar no dia do calendário filtra a lista; o chip volta para o mês todo.
    await tester.tap(find.byTooltip('Ver só o dia ${today.day}'));
    await tester.pumpAndSettle();
    expect(find.text('Só o dia ${today.day}'), findsOneWidget);
    expect(find.text('Aluguel'), findsOneWidget);
    await tester.tap(find.byTooltip('Ver mês todo').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Só o dia'), findsNothing);
  });

  testWidgets('Agenda cabe em janelas menores', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in const [Size(1000, 900), Size(700, 900)]) {
      await tester.pumpWidget(const SizedBox());
      final s = await state();
      await open(tester, s, size);
      expect(tester.takeException(), isNull, reason: 'tamanho $size');
      expect(find.text('Aluguel'), findsOneWidget, reason: 'tamanho $size');
    }
  });

  testWidgets('Agenda estreita: botões viram ícones e nada estoura', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    final s = await state();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: const MaterialApp(home: Scaffold(body: AgendaScreen())),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Pagar'), findsNothing);
    await tester.tap(find.byTooltip('Marcar como pago'));
    await tester.pumpAndSettle();
    expect(s.data.expenses.first.paidMonths, contains(YearMonth.now().key));
  });
}
