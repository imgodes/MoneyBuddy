import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/data/demo_data.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/widgets/common.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  const msg = 'Explicação de teste do termo.';

  Future<void> pumpTip(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(onPressed: null, child: Text('Antes')),
            Text('Termo'),
            InfoTip(term: 'Termo', message: msg),
          ]),
        ),
      ),
    ));
  }

  testWidgets('ⓘ: clicar mostra a explicação, sem abrir janela', (tester) async {
    await pumpTip(tester);
    expect(find.text(msg), findsNothing);
    await tester.tap(find.byIcon(Icons.info_outline));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(msg), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    // Clicar em qualquer outro lugar fecha.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text(msg), findsNothing);
  });

  testWidgets('ⓘ: passar o mouse mostra a explicação', (tester) async {
    await pumpTip(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byIcon(Icons.info_outline)));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text(msg), findsOneWidget);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
  });

  testWidgets('ⓘ: chega pelo teclado e o leitor de tela lê a pergunta e a explicação', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpTip(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('O que é Termo?')),
      matchesSemantics(label: 'O que é Termo?', hint: msg, isButton: true, isFocusable: true, hasTapAction: true, hasFocusAction: true),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(msg), findsOneWidget);
    semantics.dispose();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
  });

  testWidgets('Início e Futuro explicam os termos no ⓘ', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.data = demoData();
    s.updateFirstSteps(tipsOff: true); // sem balões do tour
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: s),
        ChangeNotifierProvider(create: (_) => UpdateService()),
      ],
      child: const MoneyBuddyApp(),
    ));
    await tester.pumpAndSettle();

    Finder tip(String term) => find.byWidgetPredicate((w) => w is InfoTip && w.term == term);
    expect(tip('Livre para gastar'), findsOneWidget);
    expect(tip('Saúde financeira'), findsOneWidget);
    // A explicação do Livre para gastar saiu do cartão e ficou no ⓘ.
    expect(find.textContaining('menos tudo o que está previsto sair'), findsNothing);
    await tester.tap(tip('Livre para gastar'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('menos tudo o que está previsto sair'), findsOneWidget);
    await tester.tapAt(const Offset(700, 990));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Futuro').first);
    await tester.pumpAndSettle();
    expect(tip('Sobra'), findsOneWidget);
    expect(tip('Em conta'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
