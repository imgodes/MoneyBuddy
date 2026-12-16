import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  Future<AppState> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.updateFirstSteps(tipsOff: true); // e os balões do tour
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

  Future<void> go(WidgetTester tester, String tab) async {
    await tester.tap(find.text(tab).first);
    await tester.pumpAndSettle();
  }

  Future<void> closeForm(WidgetTester tester) async {
    await tester.tap(find.text('Cancelar').last);
    await tester.pumpAndSettle();
  }

  testWidgets('app vazio: cada tela diz para que serve e oferece a primeira ação', (tester) async {
    await open(tester);
    final month = YearMonth.now().label;

    await go(tester, 'Agenda');
    expect(find.text('Nenhuma conta para acompanhar ainda'), findsOneWidget);
    expect(find.text('Importar fatura'), findsWidgets);
    await tester.tap(find.text('Adicionar conta fixa'));
    await tester.pumpAndSettle();
    expect(find.text('Novo gasto'), findsOneWidget);
    await closeForm(tester);

    await go(tester, 'Lançamentos');
    expect(find.text('Nenhum gasto em $month'), findsOneWidget);
    await tester.tap(find.text('Receitas').first);
    await tester.pumpAndSettle();
    expect(find.text('Nenhum gasto em $month'), findsNothing);
    expect(find.text('Nenhuma receita em $month'), findsOneWidget);
    await tester.tap(find.text('Cadastrar receita'));
    await tester.pumpAndSettle();
    expect(find.text('Nova receita'), findsOneWidget);
    await closeForm(tester);

    await go(tester, 'Dívidas');
    expect(find.text('Nenhuma dívida cadastrada'), findsOneWidget);
    // Com a tela vazia, o "Adicionar dívida" aparece uma vez só, no próprio aviso.
    expect(find.text('Adicionar dívida'), findsOneWidget);

    await go(tester, 'Investimentos');
    expect(find.text('Comece a acompanhar o que você guarda'), findsOneWidget);
    expect(find.text('Adicionar investimento'), findsOneWidget);

    await go(tester, 'Planos');
    expect(find.text('Planeje uma compra grande'), findsOneWidget);

    await go(tester, 'Futuro');
    expect(find.text('A projeção precisa da sua renda e das contas'), findsOneWidget);
    expect(find.textContaining('Se tudo seguir como está'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Futuro sem renda leva aos Primeiros passos, mesmo escondidos', (tester) async {
    final s = await open(tester);
    s.updateFirstSteps(hidden: true);
    await go(tester, 'Futuro');
    await tester.tap(find.text('Ver Primeiros passos'));
    await tester.pumpAndSettle();
    expect(s.data.settings.firstStepsHidden, isFalse);
    expect(find.text('Primeiros passos'), findsOneWidget);
    expect(find.text('Saúde financeira'), findsOneWidget);

    // Com renda cadastrada, o Futuro volta a mostrar a projeção.
    await tester.tap(find.text('Lançamentos').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Receitas').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cadastrar receita'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Descrição'), 'Salário');
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor mensal (líquido)'), '5000');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();
    expect(s.data.incomes, hasLength(1));
    await go(tester, 'Futuro');
    expect(find.textContaining('Se tudo seguir como está'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
