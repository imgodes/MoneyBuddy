// Extrato fictício no formato do CSV do Santander (do mais novo para o mais antigo).
import 'package:flutter_test/flutter_test.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/import/bank_import.dart';
import 'package:money_buddy/import/bank_statement.dart';
import 'package:money_buddy/logic/finance.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:shared_preferences/shared_preferences.dart';

const santanderCsv = '''\uFEFFLançamentos:
Data;Descrição;Detalhe;Valor;Saldo
10/12/2026;Pix enviado;Mercado Exemplo;-R\$ 200,00;R\$ 3.477,51
08/12/2026;Pix recebido;Amigo Exemplo;R\$ 150,00;R\$ 3.677,51
07/12/2026;Remuneracao aplicacao automatica;;R\$ 0,01;R\$ 3.527,51
06/12/2026;Pix devolvido;Loja Exemplo;R\$ 80,00;R\$ 3.527,50
06/12/2026;Pix enviado;Loja Exemplo;-R\$ 80,00;R\$ 3.447,50
05/12/2026;Pix enviado;Energia Exemplo;-R\$ 102,50;R\$ 3.527,50
05/12/2026;Liquido de vencimento;Empresa Exemplo;R\$ 3.000,00;R\$ 3.630,00
01/12/2026;Transferencia para conta poupanca;Para: 0000.00.000000-0;-R\$ 300,00;R\$ 630,00
28/11/2026;Debito visa electron brasil;28/11 Streaming Exemplo;-R\$ 20,00;R\$ 930,00
20/11/2026;Pix enviado;Padaria Exemplo;-R\$ 50,00;R\$ 950,00
''';

final dec = YearMonth(2026, 12);

AppData appData() => AppData(
  categories: [Category(id: 'casa', name: 'Casa', group: ExpenseGroup.fixed, color: 0xFF26A69A)],
  incomes: [Income(id: 'sal', description: 'Salário', amount: 3000, startMonth: YearMonth(2026, 1), payDay: 5)],
  expenses: [
    Expense(
      id: 'luz',
      description: 'Energia',
      group: ExpenseGroup.fixed,
      categoryId: 'casa',
      amount: 100,
      date: DateTime(2026, 1, 5),
      recurring: true,
    ),
    Expense(
      id: 'mercado',
      description: 'Mercado',
      group: ExpenseGroup.variable,
      categoryId: Expense.uncategorized,
      amount: 200,
      date: DateTime(2026, 12, 9),
    ),
  ],
);

void main() {
  group('Santander CSV', () {
    test('reconhece e lê em ordem cronológica', () {
      expect(SantanderCsvParser.looksLike(santanderCsv), isTrue);
      expect(SantanderCsvParser.looksLike('date,title,amount\n'), isFalse);
      final st = SantanderCsvParser.parse(santanderCsv);
      expect(st.bank, 'Santander');
      expect(st.lines, hasLength(10));
      expect(st.lines.first.title, 'Padaria Exemplo');
      expect(st.lines.last.title, 'Mercado Exemplo');
      expect(st.lines[1].title, 'Streaming Exemplo'); // sem a data repetida no detalhe
      expect(st.lines[7].title, 'Remuneracao aplicacao automatica'); // sem detalhe: usa o tipo
      expect(st.lines[3].title, 'Empresa Exemplo'); // mesmo dia: a ordem que fecha os saldos
      expect(st.lines[5].amount, -80);
      expect(st.lines[6].amount, 80); // devolvido depois do enviado, mesmo dia
      expect(st.balancesChain, isTrue);
      expect(st.startBalance, 1000);
      expect(st.endBalance, 3477.51);
    });

    test('saldo inicial só dos meses cobertos desde o dia 1', () {
      final st = SantanderCsvParser.parse(santanderCsv);
      expect(st.openingBalances(), {dec: 930.0});
    });

    test('arquivo do mais antigo para o mais novo dá o mesmo resultado', () {
      final lines = santanderCsv.trim().split('\n');
      final flipped = [...lines.take(2), ...lines.skip(2).toList().reversed].join('\n');
      final st = SantanderCsvParser.parse(flipped);
      expect(st.lines.first.title, 'Padaria Exemplo');
      expect(st.lines[5].amount, -80);
      expect(st.openingBalances(), {dec: 930.0});
    });

    test('saldos que não fecham: não sugere saldo inicial', () {
      final broken = santanderCsv.replaceFirst('R\$ 630,00', 'R\$ 600,00');
      final st = SantanderCsvParser.parse(broken);
      expect(st.balancesChain, isFalse);
      expect(st.openingBalances(), isEmpty);
    });
  });

  group('análise do extrato', () {
    List<BankCandidate> analyze(AppData d) => analyzeBankStatement(
      statement: SantanderCsvParser.parse(santanderCsv),
      from: dec,
      calc: FinanceCalculator(d, today: dec),
    );

    test('separa novo, conta do app, já lançado e ignorado', () {
      final c = analyze(appData());
      BankCandidate by(String title, [double? amount]) => c.firstWhere(
        (x) => (x.line.title == title || x.line.type == title) && (amount == null || x.line.amount == amount),
      );

      expect(c.any((x) => x.line.month < dec), isFalse); // novembro fica de fora

      expect(by('Transferencia para conta poupanca').status, BankStatus.ignored);
      expect(by('Remuneracao aplicacao automatica').reason, 'Rendimento');
      expect(by('Loja Exemplo', -80).reason, 'Pix devolvido');
      expect(by('Loja Exemplo', 80).reason, 'Pix devolvido');

      final salario = by('Empresa Exemplo');
      expect(salario.status, BankStatus.suggestion);
      expect(salario.due!.title, 'Salário');
      expect(salario.isDue, isTrue); // receita com valor exato já vem confirmada

      final luz = by('Energia Exemplo');
      expect(luz.status, BankStatus.suggestion);
      expect(luz.due!.title, 'Energia');
      expect(luz.isDue, isNull); // conta: o usuário confirma
      expect(luz.creates, isFalse);
      expect(luz.marksDue, isFalse);

      final mercado = by('Mercado Exemplo');
      expect(mercado.status, BankStatus.existing);
      expect(mercado.expense!.id, 'mercado');
      expect(mercado.stamps, isTrue);

      final amigo = by('Amigo Exemplo');
      expect(amigo.status, BankStatus.ready);
      expect(amigo.creates, isTrue);
    });

    test('importar e reimportar não duplica', () async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await s.load();
      s.data = appData();
      final st = SantanderCsvParser.parse(santanderCsv);
      final c = analyzeBankStatement(
        statement: st,
        from: dec,
        calc: FinanceCalculator(s.data, today: dec),
      );
      c.firstWhere((x) => x.line.title == 'Energia Exemplo').isDue = true;
      var n = 0;
      s.applyBankImport(
        expenses: [
          for (final x in c)
            if (x.creates && !x.isIncome) expenseFromLine(x, bank: st.bank, newId: () => 'e${n++}'),
        ],
        incomes: [
          for (final x in c)
            if (x.creates && x.isIncome) incomeFromLine(x, newId: () => 'i${n++}'),
        ],
        paid: [
          for (final x in c)
            if (x.marksDue) (source: x.due!.source, month: x.due!.month, amount: x.line.amount.abs()),
        ],
        stamps: {
          for (final x in c)
            if (x.stamps) x.expense!.id: x.key,
        },
        openings: st.openingBalances(),
      );

      final luz = s.data.expenses.firstWhere((e) => e.id == 'luz');
      expect(luz.paidMonths, contains(dec.key));
      expect(luz.overrides[dec.key], 102.5); // valor do extrato vale para dezembro
      expect(luz.amount, 100);
      expect(s.data.incomes.firstWhere((i) => i.id == 'sal').receivedMonths, contains(dec.key));
      final amigo = s.data.incomes.firstWhere((i) => i.description == 'Amigo Exemplo');
      expect((amigo.recurring, amigo.amount, amigo.startMonth, amigo.payDay), (false, 150.0, dec, 8));
      expect(amigo.receivedMonths, {dec.key});
      expect(s.data.expenses.firstWhere((e) => e.id == 'mercado').importKey, startsWith('bank|santander|'));
      expect(s.data.openingBalances, {dec.key: 930.0});

      final again = analyzeBankStatement(
        statement: st,
        from: dec,
        calc: FinanceCalculator(s.data, today: dec),
      );
      expect(again.where((x) => x.creates || x.marksDue), isEmpty);
      expect(again.firstWhere((x) => x.line.title == 'Energia Exemplo').status, BankStatus.existing);
      expect(again.firstWhere((x) => x.line.title == 'Empresa Exemplo').status, BankStatus.existing);
      expect(again.firstWhere((x) => x.line.title == 'Amigo Exemplo').status, BankStatus.duplicate);
      expect(again.firstWhere((x) => x.line.title == 'Mercado Exemplo').status, BankStatus.duplicate);
    });

    test('"é outro lançamento" vira gasto novo', () {
      final c = analyze(appData());
      final luz = c.firstWhere((x) => x.line.title == 'Energia Exemplo')..isDue = false;
      expect(luz.creates, isTrue);
      final e = expenseFromLine(luz, bank: 'Santander', newId: () => 'x');
      expect(
        (e.description, e.amount, e.cardId, e.group, e.isUncategorized),
        ('Energia Exemplo', 102.5, null, ExpenseGroup.variable, true),
      );
      expect(e.date, DateTime(2026, 12, 5));
    });
  });
}
