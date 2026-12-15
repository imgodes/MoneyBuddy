import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/import/importer.dart';
import 'package:money_buddy/import/statement_parser.dart';
import 'package:money_buddy/logic/agenda.dart';
import 'package:money_buddy/logic/billing.dart';
import 'package:money_buddy/logic/finance.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/settings_screen.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  // Fecha dia 25, vence dia 2. A pessoa recebe e paga no dia 25.
  CreditCard card({int? payDay}) => CreditCard(id: 'c', name: 'Cartão', closingDay: 25, dueDay: 2, color: 0, payDay: payDay);

  test('sem dia de pagamento, a fatura conta no mês do vencimento', () {
    final c = card();
    expect(dueMonthOf(DateTime(2026, 11, 10), c), YearMonth(2026, 12));
    expect(chargeMonth(DateTime(2026, 11, 10), c), YearMonth(2026, 12));
    expect(dueDateFor(YearMonth(2026, 12), c), DateTime(2026, 12, 2));
    expect(payDateFor(YearMonth(2026, 12), c), DateTime(2026, 12, 2));
  });

  test('pagando antes do vencimento, a fatura de 02/12 conta em novembro', () {
    final c = card(payDay: 25);
    expect(c.paysMonthBefore, isTrue);
    // Compra em 10/11: fatura fecha 25/11, vence 02/12 e é paga 25/11.
    expect(dueMonthOf(DateTime(2026, 11, 10), c), YearMonth(2026, 12));
    expect(chargeMonth(DateTime(2026, 11, 10), c), YearMonth(2026, 11));
    expect(dueDateFor(YearMonth(2026, 11), c), DateTime(2026, 12, 2));
    expect(payDateFor(YearMonth(2026, 11), c), DateTime(2026, 11, 25));
    // Compra depois do fechamento vai para a fatura de janeiro, paga em dezembro.
    expect(chargeMonth(DateTime(2026, 11, 26), c), YearMonth(2026, 12));
    expect(cardDatesLabel(c), 'Fecha dia 25 · vence dia 2 · você paga dia 25 (mês anterior)');
  });

  test('pagar no mesmo mês do vencimento, só que antes, não muda o mês', () {
    final c = CreditCard(id: 'c', name: 'Cartão', closingDay: 3, dueDay: 10, color: 0, payDay: 5);
    expect(c.paysMonthBefore, isFalse);
    expect(chargeMonth(DateTime(2026, 11, 20), c), YearMonth(2026, 12));
    expect(payDateFor(YearMonth(2026, 12), c), DateTime(2026, 12, 5));
  });

  test('valida o dia de pagamento contra o fechamento', () {
    expect(payDayProblem(closingDay: 25, dueDay: 2, payDay: 25), isNull);
    expect(payDayProblem(closingDay: 25, dueDay: 2, payDay: 28), isNull);
    expect(payDayProblem(closingDay: 25, dueDay: 2, payDay: 1), isNull);
    expect(payDayProblem(closingDay: 25, dueDay: 2, payDay: 20), contains('fecha'));
    expect(payDayProblem(closingDay: 3, dueDay: 10, payDay: 5), isNull);
    expect(payDayProblem(closingDay: 3, dueDay: 10, payDay: 2), contains('fecha'));
    expect(payDayProblem(closingDay: 3, dueDay: 10, payDay: 25), contains('ainda não fechou'));
  });

  test('gastos, parcelas e importação entram no mês do pagamento', () {
    final c = card(payDay: 25);
    final d = AppData(
      cards: [c],
      expenses: [
        Expense(
          id: 'a',
          description: 'Compra',
          group: ExpenseGroup.variable,
          categoryId: 'x',
          amount: 300,
          date: DateTime(2026, 11, 10),
          cardId: 'c',
        ),
        Expense(
          id: 'p',
          description: 'Parcelado',
          group: ExpenseGroup.variable,
          categoryId: 'x',
          amount: 100,
          date: DateTime(2026, 11, 10),
          cardId: 'c',
          installments: 3,
        ),
        // Importado da fatura que vence em 02/12 (chargeStart guarda o mês do vencimento).
        Expense(
          id: 'i',
          description: 'Importado',
          group: ExpenseGroup.variable,
          categoryId: 'x',
          amount: 50,
          date: DateTime(2026, 10, 30),
          cardId: 'c',
          chargeStart: YearMonth(2026, 12),
        ),
      ],
    );
    final calc = FinanceCalculator(d);
    expect(calc.cardInvoices(YearMonth(2026, 11))[c], 450);
    expect(calc.cardInvoices(YearMonth(2026, 12))[c], 100);
    expect(calc.occurrences(YearMonth(2027, 1)).map((o) => o.expense.id), ['p']);
    expect(calc.occurrences(YearMonth(2027, 2)), isEmpty);

    final bill = dueItems(calc, YearMonth(2026, 11)).singleWhere((i) => i.title == 'Fatura Cartão');
    expect(bill.date, DateTime(2026, 11, 25));
    expect(bill.subtitle, contains('vence 02/12/2026'));

    // A fatura importada é identificada pelo vencimento, não pelo mês em que é paga.
    final s = ParsedStatement(
      bank: 'X',
      items: [
        StatementItem(date: DateTime(2026, 11, 20), description: 'Y', baseDescription: 'Y', amount: 1, kind: ItemKind.purchase),
      ],
    );
    expect(guessInvoiceMonth(s, card: c, fallback: YearMonth(2000, 1)), YearMonth(2026, 12));
  });

  test('mudar para pagar antes leva junto as faturas já marcadas como pagas', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.upsertCard(card()..paidMonths.add('2026-12'));
    s.upsertCard(card(payDay: 25)..paidMonths.add('2026-12'));
    expect(s.data.cards.single.paidMonths, {'2026-11'});
    s.upsertCard(card()..paidMonths.add('2026-11'));
    expect(s.data.cards.single.paidMonths, {'2026-12'});
  });

  testWidgets('formulário do cartão salva o dia de pagamento e explica o mês', (tester) async {
    tester.view.physicalSize = const Size(1000, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: const MaterialApp(home: Scaffold(body: CardForm())),
      ),
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'Nome'), 'Cartão');
    await tester.enterText(find.widgetWithText(TextFormField, 'Dia de vencimento'), '2');
    await tester.enterText(find.widgetWithText(TextFormField, 'Dia em que você paga (opcional)'), '20');
    await tester.pump();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(find.text('A fatura só fecha no dia 25'), findsOneWidget);
    expect(s.data.cards, isEmpty);

    await tester.enterText(find.widgetWithText(TextFormField, 'Dia em que você paga (opcional)'), '25');
    await tester.pump();
    expect(find.textContaining('entra nas contas de'), findsOneWidget);
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(s.data.cards.single.payDay, 25);
    expect(s.data.cards.single.paysMonthBefore, isTrue);
  });

  test('payDay vai e volta no JSON e é opcional', () {
    expect(CreditCard.fromJson(card(payDay: 25).toJson()).payDay, 25);
    expect(card().toJson().containsKey('payDay'), isFalse);
    expect(CreditCard.fromJson(card().toJson()).payDay, isNull);
  });
}
