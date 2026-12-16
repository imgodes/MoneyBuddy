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
    state.finishOnboarding(); // pula o assistente inicial
    state.updateFirstSteps(tipsOff: true); // e os balões do tour

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: state),
        ChangeNotifierProvider(create: (_) => UpdateService()),
      ],
      child: const MoneyBuddyApp(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Saúde financeira'), findsOneWidget);
    for (final group in ['Dia a dia', 'Patrimônio', 'Planejamento', 'Novo lançamento']) {
      expect(find.text(group), findsOneWidget);
    }

    // Saldo da conta no início do mês (aceita negativo) entra no saldo previsto.
    expect(find.text('Toque para informar o saldo da conta'), findsOneWidget);
    await tester.tap(find.text('Saldo inicial'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).last, '-3,60');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(state.data.openingBalances[state.selectedMonth.key], -3.6);
    expect(find.text('Informado por você'), findsOneWidget);

    for (final tab in ['Agenda', 'Lançamentos', 'Dívidas', 'Investimentos', 'Futuro', 'Planos', 'Início']) {
      await tester.tap(find.text(tab).first);
      await tester.pumpAndSettle();
    }

    // Plano de compra com caixinha nova, criado pela tela.
    await tester.tap(find.text('Planos').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Criar plano'));
    await tester.pumpAndSettle();
    expect(find.text('Novo plano de compra'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'O que você quer comprar?'), 'Viagem');
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor'), '3000');
    await tester.pumpAndSettle();
    expect(find.textContaining('Aporte necessário'), findsOneWidget);
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(state.data.plans.single.name, 'Viagem');
    expect(state.data.plans.single.installments, 4);
    expect(state.data.investments.single.name, 'Caixinha Viagem');
    expect(state.data.investments.single.plannedMonthlyContribution, greaterThan(0));
    expect(find.text('Caixinha Viagem'), findsOneWidget);

    // O plano mais próximo já vem com a comparação aberta; o cronograma fica no detalhe.
    expect(find.text('Compare as formas de pagar'), findsOneWidget);
    expect(find.text('4× sem caixinha'), findsOneWidget);
    await tester.ensureVisible(find.text('Ver cronograma'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver cronograma'));
    await tester.pumpAndSettle();
    expect(find.text('Cronograma'), findsOneWidget);
    expect(find.text('4× sem caixinha'), findsOneWidget);
    await tester.tap(find.text('Marcar como comprado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(state.data.plans.single.bought, isTrue);
    expect(find.text('Desfazer compra'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6)); // aviso "Compra registrada" some
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Cronograma'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Início').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Lançamentos').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gastos variáveis').first);
    await tester.pumpAndSettle();
    expect(find.text('Mercado'), findsOneWidget);
    await tester.tap(find.text('Gasto variável'));
    await tester.pumpAndSettle();
    expect(find.text('Novo gasto'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
