import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/import/statement_parser.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/import_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  /// Fatura fictícia: duas compras, um pagamento e um estorno.
  final st = ParsedStatement(
    bank: 'Banco Teste',
    dueDate: DateTime(2026, 12, 10),
    total: 130,
    items: [
      StatementItem(
        date: DateTime(2026, 11, 20),
        description: 'MERCADO EXEMPLO',
        baseDescription: 'MERCADO EXEMPLO',
        amount: 100,
        kind: ItemKind.purchase,
      ),
      StatementItem(
        date: DateTime(2026, 11, 18),
        description: 'LOJA EXEMPLO 2/4',
        baseDescription: 'LOJA EXEMPLO',
        amount: 50,
        kind: ItemKind.purchase,
        installment: 2,
        installments: 4,
      ),
      StatementItem(
        date: DateTime(2026, 11, 12),
        description: 'Pagamento recebido',
        baseDescription: 'Pagamento recebido',
        amount: -500,
        kind: ItemKind.payment,
      ),
      StatementItem(
        date: DateTime(2026, 11, 9),
        description: 'Estorno - Loja Online',
        baseDescription: 'Estorno - Loja Online',
        amount: -20,
        kind: ItemKind.refund,
      ),
    ],
  );

  Future<(AppState, String? Function())> open(
    WidgetTester tester,
    Size size, {
    bool preloaded = true,
    CreditCard? card,
    void Function(AppState s)? before,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.upsertCard(card ?? CreditCard(id: 'bt', name: 'Banco Teste', closingDay: 3, dueDay: 10, color: 0xFF5C6BC0));
    before?.call(s);
    String? result;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async => result = await Navigator.of(context).push<String>(
                    MaterialPageRoute(builder: (_) => ImportScreen(preloaded: preloaded ? ('fatura_teste.csv', st) : null)),
                  ),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    return (s, () => result);
  }

  testWidgets('revisão em grupos, resumo ao lado e importação', (tester) async {
    addTearDown(tester.view.reset);
    final (s, result) = await open(tester, const Size(1300, 1100));

    expect(find.text('Revisão final'.toUpperCase()), findsOneWidget);
    expect(find.text('10 de dezembro de 2026'), findsOneWidget);
    expect(find.text('2 compras novas'), findsOneWidget);
    // Pagamentos e estornos começam recolhidos.
    expect(find.textContaining('Pagamentos e estornos ficam de fora.', findRichText: true), findsOneWidget);
    expect(find.text('Estorno - Loja Online'), findsNothing);
    await tester.tap(find.text('Ver 2 itens'));
    await tester.pumpAndSettle();
    expect(find.text('Já estava no app'), findsNothing);
    expect(find.textContaining('18 nov · parcela 2/4 de R\$ 200,00', findRichText: true), findsOneWidget);
    expect(find.text('R\$ 150,00'), findsOneWidget);
    expect(find.text('2 de 4 transações entram'), findsOneWidget);
    expect(find.text('Total da fatura: R\$ 130,00.'), findsOneWidget);

    // Estorno marcado abate dos gastos e passa a bater com o total.
    await tester.tap(find.text('Estorno - Loja Online'));
    await tester.pumpAndSettle();
    expect(find.text('Estorno · abate dos gastos'), findsOneWidget);
    expect(find.text('Bate com o total da fatura (R\$ 130,00).'), findsOneWidget);
    expect(find.text('Importar 3 lançamentos'), findsOneWidget);

    // O pagamento não pode ser marcado.
    await tester.tap(find.text('Pagamento recebido'));
    await tester.pumpAndSettle();
    expect(find.text('Importar 3 lançamentos'), findsOneWidget);

    await tester.tap(find.text('Selecionar todas'));
    await tester.pumpAndSettle();
    expect(find.text('Importar 1 lançamento'), findsOneWidget);
    await tester.tap(find.text('Selecionar todas'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Importar 3 lançamentos'));
    await tester.pumpAndSettle();
    expect(s.data.expenses.length, 3);
    expect(s.data.expenses.every((e) => e.isUncategorized), isTrue);
    expect(result(), contains('3 lançamentos importados.'));
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });

  testWidgets('cartão pago no mês anterior: a revisão mostra o vencimento do documento', (tester) async {
    addTearDown(tester.view.reset);
    // Fecha 25/11, vence 10/12 e é paga em 28/11: sai do caixa em novembro, mas vence em dezembro.
    final card = CreditCard(id: 'bt', name: 'Banco Teste', closingDay: 25, dueDay: 10, payDay: 28, color: 0xFF5C6BC0);
    final (s, _) = await open(tester, const Size(1300, 1100), card: card);
    expect(find.text('10 de dezembro de 2026'), findsOneWidget);
    expect(find.text('10 de janeiro de 2027'), findsNothing);

    await tester.tap(find.text('Importar 2 lançamentos'));
    await tester.pumpAndSettle();
    final mercado = s.data.expenses.firstWhere((e) => e.description == 'MERCADO EXEMPLO');
    expect(mercado.chargeStart?.key, '2026-12');
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('categoria vem de compra igual já categorizada, e dá para escolher na revisão', (tester) async {
    addTearDown(tester.view.reset);
    final (s, _) = await open(tester, const Size(1300, 1100), before: (s) {
      s.upsertCategory(Category(id: 'merc', name: 'Feira', group: ExpenseGroup.variable, color: 0xFF8E6BBF));
      s.upsertExpense(
        Expense(
          id: 'antigo',
          description: 'MERCADO EXEMPLO',
          group: ExpenseGroup.variable,
          categoryId: 'merc',
          amount: 10,
          date: DateTime(2026, 9, 5),
        ),
      );
    });
    expect(find.text('1 de 2'), findsOneWidget); // categorias preenchidas
    expect(find.text('Feira'), findsWidgets);
    await tester.tap(find.text('Importar 2 lançamentos'));
    await tester.pumpAndSettle();
    final novo = s.data.expenses.firstWhere((e) => e.description == 'MERCADO EXEMPLO' && e.id != 'antigo');
    expect(novo.categoryId, 'merc');
    expect(s.data.expenses.where((e) => e.isUncategorized), hasLength(1));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('cabe em janelas menores e a tela inicial mostra as etapas', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in const [Size(1000, 900), Size(600, 900), Size(400, 900)]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester, size);
      expect(tester.takeException(), isNull, reason: 'revisão $size');
      expect(find.textContaining('Importar 2 lançamentos'), findsOneWidget, reason: 'botão $size');
      await tester.pumpWidget(const SizedBox());
      await open(tester, size, preloaded: false);
      expect(tester.takeException(), isNull, reason: 'início $size');
      expect(find.text('Escolher arquivo'), findsOneWidget, reason: 'botão $size');
    }
    await tester.pump(const Duration(seconds: 1));
  });
}
