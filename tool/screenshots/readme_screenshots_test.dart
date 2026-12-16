// Gera as imagens do README (docs/screenshots/) com dados FICTÍCIOS.
//
//   flutter test tool/screenshots/readme_screenshots_test.dart
//
// Fica fora de test/ para não rodar no CI. As datas são relativas ao mês atual,
// então dá para regenerar as imagens a qualquer momento.
//
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/data/demo_data.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/logic/scenario.dart';
import 'package:money_buddy/screens/home_shell.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _outDir = 'docs/screenshots';
const _size = Size(1440, 900);
const _pixelRatio = 1.5;
final _boundary = GlobalKey();

final cur = YearMonth.now();
DateTime d(int monthOffset, int day) {
  final m = cur.add(monthOffset);
  return DateTime(m.year, m.month, day);
}

/// Fatura fictícia do Nubank (CSV) para a tela de importação.
String demoNubankCsv() {
  final f = DateFormat('yyyy-MM-dd');
  String row(DateTime date, String title, String amount) => '${f.format(date)},$title,"$amount"';
  return [
    'date,title,amount',
    row(d(0, 1), 'Mercado Bom Preço', '156,80'),
    row(d(-1, 30), 'Posto Exemplo', '210,00'),
    row(d(-1, 28), 'Loja de Esportes - Parcela 2/5', '89,90'),
    row(d(-1, 27), 'Farmácia Central', '47,35'),
    row(d(-1, 24), 'Pizzaria do Bairro', '78,00'),
    row(d(-1, 20), 'Livraria Online - NuPay - 1/3', '63,30'),
    row(d(-1, 12), 'Pagamento recebido', '- 1.250,00'),
    row(d(-1, 9), 'Estorno - Loja Online', '- 39,90'),
    row(d(-1, 6), 'Cafeteria Central', '23,50'),
  ].join('\n');
}

class _FakeFileSelector extends FileSelectorPlatform {
  @override
  Future<XFile?> openFile({List<XTypeGroup>? acceptedTypeGroups, String? initialDirectory, String? confirmButtonText}) async {
    final name = 'Nubank_${cur.year}-${cur.month.toString().padLeft(2, '0')}-10.csv';
    return XFile.fromData(
      Uint8List.fromList(utf8.encode(demoNubankCsv())),
      name: name,
      path: name,
      mimeType: 'text/csv',
    );
  }
}

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT']!;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> f(String name) async => ByteData.sublistView(File('$dir/$name').readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final w in ['Regular', 'Medium', 'Bold', 'Light']) {
    roboto.addFont(f('Roboto-$w.ttf'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(f('MaterialIcons-Regular.otf'))).load();
}

Future<void> _shot(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  // Sem anel de foco do teclado nas imagens.
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_boundary));
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$_outDir/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

Future<void> _go(WidgetTester tester, String tab) async {
  await tester.tap(find.text(tab).first);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
    FileSelectorPlatform.instance = _FakeFileSelector();
  });

  Future<AppState> start(WidgetTester tester, {Brightness brightness = Brightness.light}) async {
    // O flutter_test troca sombras por contornos pretos; aqui queremos as sombras reais.
    debugDisableShadows = false;
    tester.view.physicalSize = _size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.platformBrightnessTestValue = brightness;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    SharedPreferences.setMockInitialValues({'money_buddy_data_v1': jsonEncode(demoData().toJson())});
    final state = AppState();
    await state.load();
    state.updateFirstSteps(tipsOff: true); // sem balões do tour nas imagens
    // Ajusta o aporte das caixinhas e registra a compra do sofá (metade paga pela caixinha).
    for (final p in [...state.data.plans]) {
      state.upsertPlan(p);
    }
    final sofa = state.data.plans.singleWhere((p) => p.id == 'plano-sofa');
    state.buyPlan(sofa, date: d(-1, 8), total: 2400, installments: 4, cardId: 'inter', savingsUsed: 1200);
    await tester.pumpWidget(RepaintBoundary(
      key: _boundary,
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: state),
          ChangeNotifierProvider(create: (_) => UpdateService()),
        ],
        child: const MoneyBuddyApp(),
      ),
    ));
    await tester.pump();
    await tester.runAsync(() => precacheImage(const AssetImage('assets/icon/icon.png'), tester.element(find.byType(HomeShell))));
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('telas do README', (tester) async {
    final state = await start(tester);
    await _shot(tester, 'resumo');
    await tester.runAsync(() => Scrollable.ensureVisible(tester.element(find.text('Orçamento por categoria')), alignment: 0));
    await _shot(tester, 'resumo-categorias');
    await tester.runAsync(() => Scrollable.ensureVisible(tester.element(find.text('Parcelas').first), alignment: 0));
    await _shot(tester, 'resumo-parcelas');

    await _go(tester, 'Agenda');
    await _shot(tester, 'vencimentos');

    await _go(tester, 'Lançamentos');
    await tester.tap(find.text('Gastos variáveis').first);
    await _shot(tester, 'lancamentos');

    await _go(tester, 'Dívidas');
    await _shot(tester, 'dividas');

    await _go(tester, 'Investimentos');
    await _shot(tester, 'investimentos');

    await _go(tester, 'Planos');
    await _shot(tester, 'planos');
    // "Posso comprar?" da viagem, dentro do cartão do plano.
    await tester.ensureVisible(find.text('Posso comprar?').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Posso comprar?').last);
    await tester.pumpAndSettle();
    await tester.runAsync(() => Scrollable.ensureVisible(tester.element(find.text('Viagem de férias').first), alignment: 0));
    await _shot(tester, 'plano-posso-comprar');

    await _go(tester, 'Futuro');
    await _shot(tester, 'futuro');

    // "E se...?": salário +10%, uma compra nova parcelada, investir mais e adiantar o notebook.
    final next = YearMonth.now().add(1);
    state.upsertAdjustment(IncomeChange('sim-salario', value: 0.10, percent: true, from: next));
    state.upsertAdjustment(NewInstallment('sim-celular', description: 'Celular novo', amount: 350, count: 10, from: next));
    state.upsertAdjustment(ExtraInvestment('sim-aporte', amount: 300, from: YearMonth.now()));
    await tester.pumpAndSettle();
    final adiantar = find.descendant(
      of: find.ancestor(of: find.text('Notebook'), matching: find.byType(Row)).first,
      matching: find.text('Adiantar'),
    );
    await tester.ensureVisible(adiantar);
    await tester.pumpAndSettle();
    await tester.tap(adiantar);
    await tester.pumpAndSettle();
    await tester.tap(find.text('−10%'));
    await _shot(tester, 'futuro-adiantar');
    await tester.tap(find.text('Adicionar'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Scrollable.ensureVisible(tester.element(find.text('E se...?')), alignment: 0.15));
    await _shot(tester, 'futuro-simulador');
    state.clearScenario();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Importar fatura').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Escolher arquivo').last);
    await _shot(tester, 'importar');
    await tester.tap(find.text('Cancelar').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Configurações').first);
    await _shot(tester, 'configuracoes');
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    await _go(tester, 'Investimentos');
    await tester.ensureVisible(find.text('Quanto vou ter em X anos?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quanto vou ter em X anos?'));
    await _shot(tester, 'simulador');
    expect(tester.takeException(), isNull);
    debugDisableShadows = true;
  });

  testWidgets('resumo no tema escuro', (tester) async {
    await start(tester, brightness: Brightness.dark);
    await _shot(tester, 'resumo-escuro');
    expect(tester.takeException(), isNull);
    debugDisableShadows = true;
  });
}
