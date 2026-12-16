import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/utils/format.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  final now = YearMonth.now();
  String name(YearMonth ym) => DateFormat('MMMM', 'pt_BR').format(ym.firstDay);
  late final monthName = name(now); // só depois do setUpAll (locale)

  Future<AppState> load(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    final s = AppState();
    await s.load();
    return s;
  }

  group('quando o assistente aparece', () {
    test('app novo: aparece', () async {
      expect((await load({})).onboarding, isTrue);
    });

    test('quem já tem dados (backup de antes da 2.0) não vê', () async {
      final old = {
        'settings': {'inflationRate': 0.045},
        'incomes': [Income(id: 'i', description: 'Salário', amount: 3000, startMonth: now.add(-2)).toJson()],
      };
      expect((await load({'money_buddy_data_v1': jsonEncode(old)})).onboarding, isFalse);
    });

    test('"Fazer depois" sem preencher nada não volta a aparecer', () async {
      final s = await load({});
      s.finishOnboarding();
      await s.flush();
      final raw = (await SharedPreferences.getInstance()).getString('money_buddy_data_v1')!;
      expect((await load({'money_buddy_data_v1': raw})).onboarding, isFalse);
    });

    test('restaurar backup fecha; apagar tudo reabre', () async {
      final s = await load({});
      s.importJson(jsonEncode(AppData().toJson()));
      expect(s.onboarding, isFalse);
      s.resetAll();
      expect(s.onboarding, isTrue);
      expect(s.data.settings.onboardingDone, isFalse);
    });

    test('JSON guarda só quando concluído', () {
      expect(Settings().toJson().containsKey('onboardingDone'), isFalse);
      expect(Settings.fromJson(Settings(onboardingDone: true).toJson()).onboardingDone, isTrue);
    });
  });

  Future<AppState> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final s = await load({});
    s.updateFirstSteps(tipsOff: true); // sem balões do tour no Início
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

  Future<void> type(WidgetTester tester, String label, String value) async {
    await tester.enterText(find.widgetWithText(TextFormField, label), value);
    await tester.pump();
  }

  testWidgets('"Começar de hoje": saldo, renda e contas fixas montam o mês', (tester) async {
    final s = await open(tester);
    expect(find.text('Boas-vindas ao MoneyBuddy'), findsOneWidget);

    await tap(tester, 'Começar de hoje');
    expect(find.text('Etapa 1 de 5'), findsOneWidget);
    expect(find.text('Quanto havia na conta em 1º de $monthName?'), findsOneWidget);
    // Sem valor, não avança.
    await tap(tester, 'Continuar');
    expect(find.text('Etapa 1 de 5'), findsOneWidget);
    await type(tester, 'Saldo inicial de $monthName', '1.250,00');
    await tap(tester, 'Continuar');
    expect(s.data.openingBalances[now.key], 1250);

    expect(find.text('Quanto entra por mês?'), findsOneWidget);
    await type(tester, 'Valor por mês (líquido)', '5.000,00');
    await type(tester, 'Cai no dia', '6');
    await tap(tester, 'Continuar');
    expect(s.data.incomes.single.amount, 5000);
    expect(s.data.incomes.single.payDay, 6);
    expect(s.data.incomes.single.startMonth, now);

    expect(find.text('Seus cartões de crédito'), findsOneWidget);
    await tap(tester, 'Pular esta etapa');

    expect(find.text('Contas fixas do mês'), findsOneWidget);
    await tap(tester, 'Aluguel');
    await tap(tester, 'Energia');
    await type(tester, 'Valor de Aluguel', '1.800,00');
    await tap(tester, 'Continuar');
    // Energia marcada sem valor: pede o valor.
    expect(find.text('Informe o valor'), findsOneWidget);
    await type(tester, 'Valor de Energia', '200,00');
    expect(find.text(brl(2000)), findsOneWidget);
    await tap(tester, 'Continuar');
    final fixed = s.data.expenses.where((e) => e.group == ExpenseGroup.fixed && e.recurring).toList();
    expect(fixed.map((e) => e.description), ['Aluguel', 'Energia']);
    expect(fixed.first.date, now.dateWithDay(10));
    expect(s.data.categories.firstWhere((c) => c.id == fixed.first.categoryId).name, 'Moradia');

    expect(find.text('Parcelas e dívidas que já estão rolando'), findsOneWidget);
    // Voltar e desmarcar uma conta já gravada apaga a conta.
    await tap(tester, 'Voltar');
    await tester.tap(find.widgetWithText(FilterChip, 'Energia'));
    await tester.pumpAndSettle();
    await tap(tester, 'Continuar');
    expect(s.data.expenses.map((e) => e.description), ['Aluguel']);
    await tap(tester, 'Pular esta etapa');

    expect(find.text('Tudo pronto!'), findsOneWidget);
    expect(find.text('Saldo inicial de $monthName'), findsOneWidget);
    expect(find.text('Fazer depois'), findsNothing);
    await tap(tester, 'Ir para o Início');
    expect(s.onboarding, isFalse);
    expect(s.data.settings.onboardingDone, isTrue);
    expect(find.text('Primeiros passos'), findsOneWidget);
    expect(find.textContaining('3 de 6 feitos'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"Trazer meses anteriores": saldo de um mês passado e o saldo de agora calculado', (tester) async {
    final s = await open(tester);
    await tap(tester, 'Trazer meses anteriores');
    expect(find.text('Desde quando você quer trazer?'), findsOneWidget);
    await tap(tester, 'Só o mês passado');
    await tap(tester, 'Continuar');

    final since = now.add(-1);
    final sinceName = name(since);
    await type(tester, 'Saldo inicial de $sinceName', '1.000,00');
    await tap(tester, 'Continuar');
    expect(s.data.openingBalances, {since.key: 1000.0});

    expect(find.text('Importe as faturas desses meses'), findsOneWidget);
    expect(find.text('Nenhuma fatura importada'), findsNWidgets(2));
    await tap(tester, 'Pular esta etapa');

    await type(tester, 'Valor por mês (líquido)', '3.000,00');
    await tap(tester, 'Continuar');
    // No histórico, a renda vale desde o primeiro mês trazido.
    expect(s.data.incomes.single.startMonth, since);
    await tap(tester, 'Pular esta etapa'); // cartões
    await tap(tester, 'Pular esta etapa'); // contas fixas
    await tap(tester, 'Pular esta etapa'); // dívidas

    expect(find.text('Confira o saldo de agora'), findsOneWidget);
    final agora = s.calc.openingBalance(now)! + s.calc.month(now).balanceActual;
    expect(find.text(brl(agora)), findsOneWidget);
    await tap(tester, 'Continuar');
    expect(find.text('Calculado do histórico'), findsOneWidget);
    await tap(tester, 'Ir para o Início');
    expect(s.onboarding, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('"Fazer depois" no meio guarda o que foi preenchido e vai ao Início', (tester) async {
    final s = await open(tester);
    await tap(tester, 'Começar de hoje');
    await type(tester, 'Saldo inicial de $monthName', '800,00');
    await tap(tester, 'Continuar');
    await tap(tester, 'Fazer depois');
    expect(s.onboarding, isFalse);
    expect(s.data.openingBalances[now.key], 800);
    expect(s.data.incomes, isEmpty);
    expect(find.text('Primeiros passos'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
