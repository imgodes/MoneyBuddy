import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/data/demo_data.dart';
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

  test('dados de exemplo: datas relativas ao mês atual e app já em uso', () {
    final now = YearMonth(2027, 3);
    final d = demoData(now: now);
    expect(d.openingBalances.keys, [now.key]);
    expect(d.incomes.first.startMonth, now.add(-6));
    expect(d.settings.onboardingDone, isTrue);
    expect(d.settings.firstStepsDone, isTrue);
    expect(d.settings.exampleData, isFalse);
    // Ida e volta pelo JSON (o modo de exemplo sobrevive a fechar o app).
    final s = Settings(exampleData: true);
    expect(Settings.fromJson(jsonDecode(jsonEncode(s.toJson()))).exampleData, isTrue);
    expect(Settings().toJson().containsKey('exampleData'), isFalse);
  });

  Future<AppState> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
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
    return s;
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  const banner = 'Você está explorando com dados de exemplo. ';

  testWidgets('explorar com dados de exemplo e depois começar com os seus', (tester) async {
    final s = await open(tester);
    await tap(tester, 'Explorar com dados de exemplo');
    expect(s.onboarding, isFalse);
    expect(s.data.settings.exampleData, isTrue);
    expect(s.data.incomes, isNotEmpty);
    // Primeira visita ao Início: o tour abre; pular marca como visto e avisa onde rever.
    expect(find.text('Quanto dá para gastar'), findsOneWidget);
    await tap(tester, 'Pular tour');
    expect(s.data.settings.toursSeen, {'inicio'});
    expect(find.textContaining('Configurações › Rever o tour'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // o aviso some e libera o menu
    expect(find.text('Saúde financeira'), findsOneWidget);
    expect(find.textContaining(banner, findRichText: true), findsOneWidget);
    // O exemplo mostra o app em uso: sem a lista de Primeiros passos.
    expect(find.text('Primeiros passos'), findsNothing);

    // O aviso acompanha as outras telas e pode ser escondido.
    await tap(tester, 'Futuro');
    // Tour do Futuro: dois balões, com Voltar.
    expect(find.text('1 de 2'), findsOneWidget);
    await tap(tester, 'Próximo');
    expect(find.text('E se...?'), findsWidgets);
    await tap(tester, 'Voltar');
    expect(find.text('1 de 2'), findsOneWidget);
    await tap(tester, 'Próximo');
    await tap(tester, 'Entendi');
    expect(s.data.settings.toursSeen, {'inicio', 'futuro'});
    expect(find.text('Entendi'), findsNothing);
    expect(find.textContaining(banner, findRichText: true), findsOneWidget);
    await tester.tap(find.byTooltip('Esconder aviso de dados de exemplo'));
    await tester.pumpAndSettle();
    expect(find.textContaining(banner, findRichText: true), findsNothing);
    expect(s.data.settings.exampleData, isTrue);

    // Em Configurações, dá para sair do exemplo mesmo com o aviso escondido. Cancelar não apaga nada.
    await tap(tester, 'Configurações');
    await tap(tester, 'Aparência e dados');
    expect(find.text('Dados de exemplo'), findsOneWidget);
    await tap(tester, 'Começar com meus dados');
    expect(find.text('Começar com os seus dados?'), findsOneWidget);
    await tap(tester, 'Cancelar');
    expect(s.data.settings.exampleData, isTrue);

    await tap(tester, 'Começar com meus dados');
    await tap(tester, 'Começar');
    expect(s.onboarding, isTrue);
    expect(s.data.settings.exampleData, isFalse);
    expect(s.data.incomes, isEmpty);
    expect(find.text('Boas-vindas ao MoneyBuddy'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"Começar com meus dados" no aviso volta ao assistente', (tester) async {
    final s = await open(tester);
    await tap(tester, 'Explorar com dados de exemplo');
    await tap(tester, 'Pular tour');
    await tap(tester, 'Começar com meus dados');
    await tap(tester, 'Começar');
    expect(find.text('Boas-vindas ao MoneyBuddy'), findsOneWidget);
    expect(s.data.expenses, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });
}
