import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/import/bank_statement.dart';
import 'package:money_buddy/screens/import_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'bank_import_test.dart' show appData, dec, santanderCsv;

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  Future<(AppState, String? Function())> open(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.data = appData();
    s.setMonth(dec);
    final st = SantanderCsvParser.parse(santanderCsv);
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
                    MaterialPageRoute(builder: (_) => ImportScreen(preloadedBank: ('extrato_teste.csv', st))),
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

  testWidgets('extrato: confirma a conta, usa o saldo inicial e importa', (tester) async {
    addTearDown(tester.view.reset);
    final (s, result) = await open(tester, const Size(1300, 1400));

    expect(find.text('Importar dados'), findsOneWidget);
    expect(find.textContaining('Lido como extrato Santander · 10 lançamentos'), findsOneWidget);
    expect(find.text('2 lançamentos antes de dezembro de 2026 ficam de fora.'), findsOneWidget);
    expect(find.text('Confirme: parece algo do app (2)'), findsOneWidget);
    expect(find.text('Saídas novas (0)'), findsNothing);
    expect(find.text('Entradas novas (1)'), findsOneWidget);
    expect(find.text('Já estava no app (1)'), findsOneWidget);
    expect(find.text('Ficam de fora (4)'), findsOneWidget);
    expect(find.textContaining('Saldo inicial de dezembro de 2026'), findsOneWidget);
    expect(find.text('No app: ainda não informado.'), findsOneWidget);
    expect(find.textContaining('Parece Energia (conta fixa'), findsOneWidget);
    expect(find.text('Sem resposta'), findsOneWidget);
    expect(find.text('Importar 3 alterações'), findsOneWidget);

    await tester.tap(find.text('É essa conta'));
    await tester.pumpAndSettle();
    expect(find.text('Sem resposta'), findsNothing);
    await tester.tap(find.text('Usar este valor'));
    await tester.pumpAndSettle();
    expect(find.text('Vai usar'), findsOneWidget);

    await tester.tap(find.text('Importar 5 alterações'));
    await tester.pumpAndSettle();
    final luz = s.data.expenses.firstWhere((e) => e.id == 'luz');
    expect(luz.paidMonths, contains(dec.key));
    expect(luz.overrides[dec.key], 102.5);
    expect(s.data.incomes.firstWhere((i) => i.id == 'sal').receivedMonths, contains(dec.key));
    expect(s.data.incomes.where((i) => i.description == 'Amigo Exemplo'), hasLength(1));
    expect(s.data.openingBalances, {dec.key: 930.0});
    expect(s.data.expenses, hasLength(2)); // nada de gasto novo: Mercado já estava, Energia é a conta fixa
    expect(result(), contains('1 receita importada.'));
    expect(result(), contains('2 contas marcadas como paga ou recebida.'));
    expect(result(), contains('Saldo inicial de dezembro de 2026 atualizado.'));
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });

  testWidgets('extrato cabe em janelas menores', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in const [Size(1000, 900), Size(600, 900), Size(400, 900)]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester, size);
      expect(tester.takeException(), isNull, reason: 'extrato $size');
      expect(find.text('Importar 3 alterações'), findsOneWidget, reason: 'botão $size');
    }
    await tester.pump(const Duration(seconds: 1));
  });
}
