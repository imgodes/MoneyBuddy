import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('app abre e navega entre as abas', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
    final state = AppState();
    await state.load();

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: state),
        ChangeNotifierProvider(create: (_) => UpdateService()),
      ],
      child: const MoneyBuddyApp(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Saúde financeira'), findsOneWidget);

    // Saldo da conta no início do mês (aceita negativo) entra no saldo previsto.
    expect(find.text('Toque para informar o saldo da conta'), findsOneWidget);
    await tester.tap(find.text('Saldo no início do mês'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '-3,60');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(state.data.openingBalances[state.selectedMonth.key], -3.6);
    expect(find.text('Informado por você'), findsOneWidget);

    for (final tab in ['Vencimentos', 'Lançamentos', 'Dívidas', 'Investimentos', 'Futuro', 'Resumo']) {
      await tester.tap(find.text(tab).first);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('Lançamentos').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gastos Variáveis').first);
    await tester.pumpAndSettle();
    expect(find.text('Mercado'), findsOneWidget);
    await tester.tap(find.text('Gasto'));
    await tester.pumpAndSettle();
    expect(find.text('Novo gasto'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
