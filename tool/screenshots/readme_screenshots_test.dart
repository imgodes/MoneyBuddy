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
import 'package:money_buddy/main.dart';
import 'package:money_buddy/logic/scenario.dart';
import 'package:money_buddy/models/models.dart';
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

String k(int monthOffset) => cur.add(monthOffset).key;

AppData demoData() {
  var n = 0;
  String id() => 'demo${n++}';
  Category cat(String name, ExpenseGroup g, int color, double budget) =>
      Category(id: name, name: name, group: g, color: color, monthlyBudget: budget);
  final fixed = ExpenseGroup.fixed, variable = ExpenseGroup.variable;

  Expense bill(String desc, String c, double v, int day, {Set<int> paid = const {}, String? card}) => Expense(
        id: id(),
        description: desc,
        group: fixed,
        categoryId: c,
        amount: v,
        date: d(-6, day),
        cardId: card,
        recurring: true,
        paidMonths: {for (final p in paid) k(p)},
      );
  Expense buy(String desc, String c, double v, DateTime date, String? card, {int installments = 1}) => Expense(
        id: id(),
        description: desc,
        group: variable,
        categoryId: c,
        amount: v,
        date: date,
        cardId: card,
        installments: installments,
      );

  return AppData(
    categories: [
      cat('Moradia', fixed, 0xFF5C6BC0, 2300),
      cat('Contas da casa', fixed, 0xFF26A69A, 400),
      cat('Saúde', fixed, 0xFFEF5350, 300),
      cat('Educação', fixed, 0xFF8D6E63, 200),
      cat('Assinaturas', fixed, 0xFFAB47BC, 120),
      cat('Mercado', variable, 0xFFFFA726, 900),
      cat('Restaurantes e delivery', variable, 0xFFEC407A, 400),
      cat('Lazer', variable, 0xFF42A5F5, 300),
      cat('Compras', variable, 0xFF7E57C2, 600),
      cat('Transporte e apps', variable, 0xFF66BB6A, 350),
    ],
    cards: [
      CreditCard(id: 'nu', name: 'Nubank', closingDay: 3, dueDay: 10, color: 0xFF8A05BE, paidMonths: {k(-1)}),
      CreditCard(id: 'inter', name: 'Inter', closingDay: 5, dueDay: 12, color: 0xFFFF7A00, paidMonths: {k(-1)}),
    ],
    incomes: [
      Income(id: id(), description: 'Salário', amount: 9200, startMonth: cur.add(-6), payDay: 5, receivedMonths: {k(-1), k(0)}),
      Income(id: id(), description: 'Freela de design', amount: 1200, startMonth: cur, recurring: false, payDay: 20),
    ],
    expenses: [
      bill('Aluguel', 'Moradia', 1800, 10, paid: {-1}),
      bill('Condomínio', 'Moradia', 380, 8, paid: {-1, 0}),
      bill('Energia', 'Contas da casa', 210, 3, paid: {-1}),
      bill('Internet', 'Contas da casa', 110, 20, paid: {-1}),
      bill('Academia', 'Saúde', 99, 5, paid: {-1, 0}),
      bill('Streaming de vídeo', 'Assinaturas', 55.9, 15, card: 'nu'),
      bill('Streaming de música', 'Assinaturas', 21.9, 18, card: 'inter'),
      buy('Supermercado', 'Mercado', 412.3, d(-1, 15), 'nu'),
      buy('Feira', 'Mercado', 86.5, d(-1, 22), 'inter'),
      buy('Padaria', 'Mercado', 38, d(-1, 28), 'inter'),
      buy('Restaurante', 'Restaurantes e delivery', 132, d(-1, 20), 'nu'),
      buy('Delivery', 'Restaurantes e delivery', 64.9, d(-1, 25), 'inter'),
      buy('Cinema', 'Lazer', 58, d(-1, 23), 'nu'),
      buy('Notebook', 'Compras', 389.9, d(-6, 12), 'nu', installments: 10),
      buy('Tênis de corrida', 'Compras', 133.3, d(-2, 18), 'inter', installments: 3),
      buy('Combustível', 'Transporte e apps', 180, d(-1, 29), 'inter'),
      buy('Corrida de app', 'Transporte e apps', 42.7, d(-1, 27), 'nu'),
      buy('Curso de inglês (boleto)', 'Educação', 150, d(-3, 15), null, installments: 6)..group = fixed,
      // Vindos da importação da fatura, ainda sem categoria.
      buy('PAG*LOJA EXEMPLO', Expense.uncategorized, 74.9, d(-1, 29), 'nu'),
      buy('IFD*LANCHONETE', Expense.uncategorized, 45.8, d(-1, 26), 'nu'),
    ],
    debts: [
      Debt(
        id: id(),
        name: 'Financiamento do carro',
        creditor: 'Banco Exemplo',
        monthlyPayment: 890,
        totalInstallments: 48,
        firstMonth: cur.add(-21),
        dueDay: 20,
        paidMonths: {k(-1)},
      ),
      Debt(
        id: id(),
        name: 'Empréstimo pessoal',
        creditor: 'Financeira Exemplo',
        monthlyPayment: 420,
        totalInstallments: 12,
        firstMonth: cur.add(-8),
        dueDay: 25,
        paidMonths: {k(-1)},
      ),
    ],
    investments: [
      Investment(
        id: id(),
        name: 'Reserva de emergência',
        type: 'Tesouro Selic',
        expectedAnnualRate: 0.11,
        plannedMonthlyContribution: 800,
        initialAmount: 12000,
        startMonth: cur.add(-6),
        contributions: {for (var i = -6; i <= 0; i++) k(i): 800},
        balances: {
          k(-6): 12904.4, k(-5): 13816.2, k(-4): 14736.1, k(-3): 15664.3, k(-2): 16600.9, k(-1): 17546.0, //
        },
      ),
      Investment(
        id: id(),
        name: 'Fundos imobiliários',
        type: 'FIIs',
        expectedAnnualRate: 0.10,
        plannedMonthlyContribution: 500,
        initialAmount: 5000,
        startMonth: cur.add(-6),
        contributions: {for (var i = -6; i <= 0; i++) k(i): 500},
        balances: {k(-6): 5548, k(-5): 6012.5, k(-4): 6590.2, k(-3): 7020.8, k(-2): 7611.4, k(-1): 8180.9},
      ),
      Investment(
        id: id(),
        name: 'CDB 2029',
        type: 'Renda fixa',
        expectedAnnualRate: 0.125,
        plannedMonthlyContribution: 200,
        initialAmount: 3000,
        startMonth: cur.add(-3),
        contributions: {for (var i = -3; i <= 0; i++) k(i): 200},
        balances: {k(-3): 3229.4, k(-2): 3461.9, k(-1): 3697.6},
      ),
      // Caixinhas dos planos de compra.
      Investment(
        id: 'cx-viagem',
        name: 'Caixinha Viagem',
        type: 'Renda fixa (CDB/LCI/LCA)',
        expectedAnnualRate: 0.14,
        initialAmount: 1500,
        startMonth: cur.add(-2),
        contributions: {k(-2): 450, k(-1): 450},
      ),
      Investment(
        id: 'cx-sofa',
        name: 'Caixinha Sofá',
        type: 'Renda fixa (CDB/LCI/LCA)',
        expectedAnnualRate: 0.14,
        initialAmount: 1200,
        startMonth: cur.add(-4),
      ),
    ],
    plans: [
      PurchasePlan(
        id: 'plano-viagem',
        name: 'Viagem de férias',
        amount: 6000,
        date: d(7, 15),
        installments: 6,
        cardId: 'nu',
        savingsId: 'cx-viagem',
      ),
      PurchasePlan(id: 'plano-notebook', name: 'Notebook novo', amount: 4800, cashDiscount: 0.05, date: d(4, 10)),
      PurchasePlan(
        id: 'plano-sofa',
        name: 'Sofá da sala',
        amount: 2400,
        date: d(-1, 8),
        installments: 4,
        cardId: 'inter',
        savingsId: 'cx-sofa',
      ),
    ],
    settings: Settings(currentCash: 4200, birthYear: 1995),
    openingBalances: {k(0): 1250},
  );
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
