import 'dart:convert';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/data/demo_data.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  test('tours vistos: ida e volta pelo JSON e "Rever o tour"', () async {
    final st = Settings(toursSeen: {'agenda', 'inicio'}, tipsOff: true);
    final back = Settings.fromJson(jsonDecode(jsonEncode(st.toJson())));
    expect(back.toursSeen, {'agenda', 'inicio'});
    expect(Settings().toJson().containsKey('toursSeen'), isFalse);

    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.data.settings
      ..toursSeen.addAll({'agenda', 'inicio'})
      ..tipsOff = true;
    s.resetTours();
    expect(s.data.settings.toursSeen, isEmpty);
    expect(s.data.settings.tipsOff, isFalse);
  });

  Future<AppState> open(WidgetTester tester, {Size size = const Size(1400, 1000), AppData? data}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.data = data ?? demoData();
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

  testWidgets('primeira visita de cada tela abre o tour; visto não volta sozinho', (tester) async {
    final s = await open(tester);
    expect(find.text('1 de 3'), findsOneWidget);
    expect(find.text('Quanto dá para gastar'), findsOneWidget);
    // Enquanto o tour está aberto, o resto da tela não recebe toques.
    await tester.tap(find.text('Agenda').first, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Quanto dá para gastar'), findsOneWidget);

    await tap(tester, 'Próximo');
    expect(find.text('2 de 3'), findsOneWidget);
    await tap(tester, 'Próximo');
    expect(find.text('O que precisa de você'), findsOneWidget);
    await tap(tester, 'Entendi');
    expect(s.data.settings.toursSeen, {'inicio'});
    expect(find.textContaining('Para ver de novo'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // o aviso some
    await tester.pumpAndSettle();

    // Agenda: Esc pula o tour.
    await tap(tester, 'Agenda');
    expect(find.text('O mês em três números'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('O mês em três números'), findsNothing);
    expect(s.data.settings.toursSeen, {'inicio', 'agenda'});

    // Voltar ao Início não reabre; "Como usar esta tela" abre mesmo depois de visto.
    await tap(tester, 'Início');
    expect(find.text('Pular tour'), findsNothing);
    await tap(tester, 'Como usar esta tela');
    expect(find.text('Quanto dá para gastar'), findsOneWidget);
    await tap(tester, 'Pular tour');

    // Balões desligados: telas novas não abrem o tour.
    s.updateFirstSteps(tipsOff: true);
    await tap(tester, 'Lançamentos');
    expect(find.text('Pular tour'), findsNothing);
    expect(s.data.settings.toursSeen, isNot(contains('lancamentos')));
    await tester.pump(const Duration(seconds: 5)); // o aviso some
    await tester.pumpAndSettle();
  });

  testWidgets('tela sem o que mostrar não abre o tour e explica no "Como usar esta tela"', (tester) async {
    final s = await open(tester, data: AppData());
    await tap(tester, 'Pular tour'); // Início tem os cartões do mês mesmo vazio
    await tester.pump(const Duration(seconds: 5)); // o aviso some
    await tester.pumpAndSettle();
    await tap(tester, 'Dívidas');
    expect(find.text('Pular tour'), findsNothing);
    expect(s.data.settings.toursSeen, isNot(contains('dividas')));
    await tap(tester, 'Como usar esta tela');
    expect(find.text('Cadastre algo nesta tela para ver como ela funciona.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // o aviso some
    await tester.pumpAndSettle();
  });

  testWidgets('em janela estreita o balão cabe e o tour abre pelo ícone de ajuda', (tester) async {
    final s = await open(tester, size: const Size(700, 900));
    expect(tester.takeException(), isNull);
    expect(find.text('Quanto dá para gastar'), findsOneWidget);
    await tap(tester, 'Pular tour');
    await tester.tap(find.byTooltip('Como usar esta tela'));
    await tester.pumpAndSettle();
    expect(find.text('1 de 3'), findsOneWidget);
    await tap(tester, 'Próximo');
    await tap(tester, 'Próximo');
    await tap(tester, 'Entendi');
    expect(tester.takeException(), isNull);
    expect(s.data.settings.toursSeen, {'inicio'});
    await tester.pump(const Duration(seconds: 5)); // o aviso some
    await tester.pumpAndSettle();
  });

  testWidgets('Configurações: desligar os balões e "Rever o tour"', (tester) async {
    final s = await open(tester);
    await tap(tester, 'Pular tour');
    await tester.pump(const Duration(seconds: 5)); // o aviso some
    await tester.pumpAndSettle();
    await tap(tester, 'Configurações');
    await tap(tester, 'Aparência e dados');
    expect(find.text('Balões de ajuda'), findsOneWidget);
    await tester.ensureVisible(find.byType(Switch).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(s.data.settings.tipsOff, isTrue);
    await tap(tester, 'Mostrar de novo em todas as telas');
    expect(s.data.settings.tipsOff, isFalse);
    expect(s.data.settings.toursSeen, isEmpty);
    // De volta ao Início, o tour abre de novo.
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.text('Quanto dá para gastar'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // o aviso some
    await tester.pumpAndSettle();
  });
}
