import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/logic/first_steps.dart';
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

  /// App recém-instalado: só as categorias iniciais.
  Future<AppState> fresh() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.data.settings.toursSeen.add('inicio'); // sem o tour do Início (os balões continuam ligados)
    return s;
  }

  /// Quem já usava o app: saldo, salário, aluguel e um cartão (dados fictícios).
  Future<AppState> veteran() async {
    final s = await fresh();
    final ym = YearMonth.now();
    final today = DateTime.now();
    s.data = AppData(
      categories: [
        Category(id: 'casa', name: 'Casa', group: ExpenseGroup.fixed, color: 0xFF2E6B5E),
        Category(id: 'mercado', name: 'Mercado', group: ExpenseGroup.variable, color: 0xFF8E6BBF),
      ],
      cards: [
        CreditCard(id: 'nu', name: 'Nubank', closingDay: 3, dueDay: 10, color: 0xFF8A05BE),
        CreditCard(id: 'in', name: 'Inter', closingDay: 5, dueDay: 12, color: 0xFFFF7A00),
      ],
      incomes: [Income(id: 'sal', description: 'Salário', amount: 4000, startMonth: ym, payDay: 5)],
      expenses: [
        Expense(
          id: 'alu',
          description: 'Aluguel',
          group: ExpenseGroup.fixed,
          categoryId: 'casa',
          amount: 1200,
          date: DateTime(today.year, today.month, 10),
          recurring: true,
        ),
      ],
      openingBalances: {ym.key: 2500},
    );
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    s.data.settings.toursSeen.add('inicio'); // sem o tour do Início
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
  }

  group('lógica', () {
    test('app novo: nenhum passo feito', () async {
      final s = await fresh();
      final steps = firstSteps(s.data, s.calc, YearMonth.now());
      expect(steps.map((x) => x.id), firstStepIds);
      expect(steps.where((x) => x.done), isEmpty);
    });

    test('o que já existe nos dados vem marcado, com resumo', () async {
      final s = await veteran();
      final steps = {for (final x in firstSteps(s.data, s.calc, YearMonth.now())) x.id: x};
      expect(steps['saldo']!.fromData, 'Saldo inicial: R\$ 2.500,00');
      expect(steps['renda']!.fromData, 'Salário · R\$ 4.000,00');
      expect(steps['fixas']!.fromData, '1 conta fixa');
      expect(steps['cartoes']!.fromData, 'Nubank e Inter');
      expect(steps['fatura']!.done, isFalse);
      expect(steps['orcamento']!.done, isFalse);

      s.setDefaultBudget(s.data.categories.firstWhere((c) => c.id == 'mercado'), 800);
      s.data.expenses.first.importKey = 'nubank|exemplo';
      final again = {for (final x in firstSteps(s.data, s.calc, YearMonth.now())) x.id: x};
      expect(again['orcamento']!.fromData, 'R\$ 800,00 por mês em gastos variáveis');
      expect(again['fatura']!.done, isTrue);
    });

    test('passo marcado à mão conta como feito', () async {
      final s = await fresh();
      s.setFirstStepChecked('cartoes', true);
      final cartoes = firstSteps(s.data, s.calc, YearMonth.now()).firstWhere((x) => x.id == 'cartoes');
      expect(cartoes.checked, isTrue);
      expect(cartoes.auto, isFalse);
      expect(cartoes.done, isTrue);
    });

    test('joinPt junta nomes em português', () {
      expect(joinPt([]), '');
      expect(joinPt(['A']), 'A');
      expect(joinPt(['A', 'B']), 'A e B');
      expect(joinPt(['A', 'B', 'C']), 'A, B e C');
    });

    test('JSON: ida e volta, e backup antigo abre com a lista ativa', () {
      final st = Settings(firstStepsDone: true, firstStepsHidden: true, firstStepsChecked: {'fatura', 'cartoes'}, tipsOff: true);
      final back = Settings.fromJson(jsonDecode(jsonEncode(st.toJson())));
      expect(back.firstStepsDone, isTrue);
      expect(back.firstStepsHidden, isTrue);
      expect(back.firstStepsChecked, {'cartoes', 'fatura'});
      expect(back.tipsOff, isTrue);

      final old = Settings.fromJson({'currentCash': 100, 'inflationRate': 0.04});
      expect(old.firstStepsDone, isFalse);
      expect(old.firstStepsHidden, isFalse);
      expect(old.firstStepsChecked, isEmpty);
      expect(old.tipsOff, isFalse);
      expect(Settings().toJson().keys, isNot(contains('firstStepsDone')));
    });
  });

  testWidgets('quem já usava vê a lista marcada; esconder e mostrar de novo', (tester) async {
    addTearDown(tester.view.reset);
    final s = await veteran();
    await open(tester, s);

    expect(find.text('Primeiros passos'), findsOneWidget);
    expect(find.text('Marcamos o que você já tem no app · 4 de 6 feitos'), findsOneWidget);
    expect(find.text('Nubank e Inter'), findsOneWidget);
    expect(find.text('Importar'), findsOneWidget);
    expect(find.text('Definir'), findsOneWidget);

    await tester.tap(find.byTooltip('Marcar como feito: Importar a fatura do cartão'));
    await tester.pumpAndSettle();
    expect(s.data.settings.firstStepsChecked, {'fatura'});
    expect(find.text('Marcamos o que você já tem no app · 5 de 6 feitos'), findsOneWidget);

    await tester.tap(find.text('Esconder por agora'));
    await tester.pumpAndSettle();
    expect(s.data.settings.firstStepsHidden, isTrue);
    expect(find.text('Primeiros passos escondidos · 5 de 6 feitos'), findsOneWidget);

    await tester.tap(find.text('Mostrar de novo'));
    await tester.pumpAndSettle();
    expect(find.text('Esconder por agora'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"Já conheço tudo" fecha a lista e desliga os balões, com desfazer', (tester) async {
    addTearDown(tester.view.reset);
    final s = await fresh();
    await open(tester, s);

    expect(find.text('0 de 6 feitos'), findsOneWidget);
    await tester.tap(find.text('Já conheço tudo'));
    await tester.pumpAndSettle();
    expect(s.data.settings.firstStepsDone, isTrue);
    expect(s.data.settings.tipsOff, isTrue);
    expect(find.text('Esconder por agora'), findsNothing);

    await tester.tap(find.text('Desfazer'));
    await tester.pumpAndSettle();
    expect(s.data.settings.firstStepsDone, isFalse);
    expect(s.data.settings.tipsOff, isFalse);
    expect(find.text('Esconder por agora'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('tudo feito: "Fechar lista" encerra; Configurações reabre', (tester) async {
    addTearDown(tester.view.reset);
    final s = await veteran();
    s.setFirstStepChecked('fatura', true);
    s.setFirstStepChecked('orcamento', true);
    await open(tester, s);

    expect(find.textContaining('Tudo certo!'), findsOneWidget);
    await tester.tap(find.text('Fechar lista'));
    await tester.pumpAndSettle();
    expect(s.data.settings.firstStepsDone, isTrue);
    expect(s.data.settings.tipsOff, isFalse);
    expect(find.text('Primeiros passos'), findsNothing);

    await tester.tap(find.text('Configurações'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Mostrar no Início'));
    await tester.tap(find.text('Mostrar no Início'));
    await tester.pumpAndSettle();
    expect(s.data.settings.firstStepsDone, isFalse);
    expect(find.text('Primeiros passos de volta no Início'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('"Cadastrar" dos cartões abre Configurações na seção Cartões', (tester) async {
    addTearDown(tester.view.reset);
    final s = await fresh();
    await open(tester, s);

    final row = find.ancestor(of: find.text('Cadastrar os cartões de crédito'), matching: find.byType(Row)).first;
    await tester.tap(find.descendant(of: row, matching: find.text('Cadastrar')));
    await tester.pumpAndSettle();
    expect(find.text('Categorias, orçamento, cartões, aparência e backup.'), findsOneWidget);
    expect(find.text('Novo cartão').hitTestable(), findsWidgets);
    await tester.pump(const Duration(seconds: 1));
  });
}
