import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/logic/scenario.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/debts_screen.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  final ym = YearMonth.now();

  /// Dados fictícios: um empréstimo na parcela 9/12, um financiamento na 22/48 e uma dívida já quitada.
  Future<AppState> state() async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.data = AppData(
      incomes: [Income(id: 'sal', description: 'Salário', amount: 10000, startMonth: ym.add(-30), payDay: 5)],
      debts: [
        Debt(
          id: 'emp',
          name: 'Empréstimo pessoal',
          creditor: 'Financeira Exemplo',
          monthlyPayment: 420,
          totalInstallments: 12,
          firstMonth: ym.add(-8),
          dueDay: 28,
        ),
        Debt(id: 'car', name: 'Financiamento do carro', monthlyPayment: 890, totalInstallments: 48, firstMonth: ym.add(-21)),
        Debt(id: 'old', name: 'Acordo antigo', monthlyPayment: 100, totalInstallments: 3, firstMonth: ym.add(-10)),
      ],
    );
    s.setMonth(ym);
    return s;
  }

  Future<void> open(WidgetTester tester, AppState s, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: const MaterialApp(home: Scaffold(body: DebtsScreen())),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('quando fica livre, linha do tempo e quitadas', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1200));

    final last = ym.add(26);
    final name = DateFormat('MMMM', 'pt_BR').format(last.firstDay);
    expect(find.text('${name[0].toUpperCase()}${name.substring(1)} de ${last.year}'), findsOneWidget);
    expect(find.text('Daqui a 26 meses, se você mantiver as parcelas em dia.'), findsOneWidget);
    expect(find.text('R\$ 1.310,00'), findsOneWidget); // parcelas do mês
    expect(find.text('13,10% da sua renda'), findsOneWidget);
    expect(find.text('R\$ 24.400,00'), findsOneWidget); // 3 × 420 + 26 × 890
    expect(find.text('Parcela 9 de 12 · depois desta, faltam 3'), findsOneWidget);
    expect(find.text('Quitadas'), findsOneWidget);
    expect(find.textContaining('Acordo antigo'), findsWidgets);
    expect(find.bySemanticsLabel(RegExp('Linha do tempo: Empréstimo pessoal termina em')), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // o app salva 300 ms depois de cada mudança
  });

  testWidgets('marcar como paga, desfazer e pagar outro valor', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1200));
    final emp = s.data.debts.firstWhere((d) => d.id == 'emp');

    await tester.tap(find.text('Marcar como paga').first);
    await tester.pumpAndSettle();
    expect(emp.paidMonths, contains(ym.key));
    expect(find.text('Paga'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Desfazer').first);
    await tester.pumpAndSettle();
    expect(emp.paidMonths, isEmpty);

    await tester.tap(find.text('Paguei outro valor').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '500');
    await tester.tap(find.text('Salvar').last);
    await tester.pumpAndSettle();
    expect(emp.paidAmounts[ym.key], 500);
    expect(find.text('previsto R\$ 420,00'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5)); // aviso e salvamento
  });

  testWidgets('"E se eu adiantar?" cria a simulação sem mudar a dívida', (tester) async {
    addTearDown(tester.view.reset);
    final s = await state();
    await open(tester, s, const Size(1300, 1200));

    await tester.tap(find.text('E se eu adiantar?').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adicionar').last);
    await tester.pumpAndSettle();
    final p = s.scenario.whereType<Prepayment>().single;
    expect(p.isDebt, isTrue);
    expect(p.targetId, 'emp');
    expect(s.data.debts.firstWhere((d) => d.id == 'emp').totalInstallments, 12);
    expect(find.textContaining('Simulação guardada em Futuro'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('cabe em janelas menores e mostra estado vazio', (tester) async {
    addTearDown(tester.view.reset);
    for (final size in const [Size(900, 1400), Size(600, 1600), Size(400, 1800)]) {
      await tester.pumpWidget(const SizedBox());
      await open(tester, await state(), size);
      expect(tester.takeException(), isNull, reason: 'tamanho $size');
    }
    await tester.pumpWidget(const SizedBox());
    final empty = await state();
    empty.data = AppData();
    await open(tester, empty, const Size(400, 900));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Nenhuma dívida cadastrada'), findsOneWidget);
    expect(find.text('Adicionar dívida'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
