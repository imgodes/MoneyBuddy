// Dados fictícios que imitam o formato das faturas reais.
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:money_buddy/import/importer.dart';
import 'package:money_buddy/import/statement_parser.dart';
import 'package:money_buddy/logic/billing.dart';
import 'package:money_buddy/logic/finance.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/utils/month.dart';

const nubankCsv = '''date,title,amount
2026-11-22,Loja Exemplo,"69,90"
2026-11-11,Transporte App,"16,95"
2026-11-11,Transporte App,"16,95"
2026-11-06,Pagamento recebido,"- 2.434,21"
2026-11-06,Multa por fatura atrasada,"38,33"
2026-11-06,Juros por fatura atrasada,"30,49"
2026-11-03,Valor pendente do mês anterior,"1.909,49"
2026-11-02,Estorno Loja,"-20,00"
2026-10-26,Eletronicos - NuPay - 8/12,"87,07"
2026-10-26,Artigos Esportivos - Parcela 6/10,"74,99"
''';

const interText = '''Fatura atual R\$ 1.234,56
FULANO DE TAL
1111****2222 12/11/2026 R\$1.234,56
Despesas da fatura
CARTÃO 1111****2222
Data Movimentação Beneficiário Valor
06 de out. 2026 PAGAMENTO ON LINE - + R\$ 3.191,14
Total CARTÃO 1111****2222 R\$ 0,00
CARTÃO 1111****3333
Data Movimentação Beneficiário Valor
16 de fev. 2026 LOJA ONLINE (Parcela 09 de 10) - R\$ 125,89
12 de out. 2026 PAYPRO-CHARGE.COM - R\$ 24,00
26 de out. 2026 SERVICO GRINGO
Valor e símbolo da moeda de origem: 45,01 USD
Valor em dólar americano: \$ 45,01
Cotação do dólar americano: R\$ 5,7752
- R\$ 259,94
27 de out. 2026 IOF INTERNACIONAL - R\$ 9,10
FULANO DE TAL
1111****2222 12/11/2026 R\$1.234,56
Despesas da fatura
CARTÃO 1111****3333
Data Movimentação Beneficiário Valor
04 de nov. 2026 MERCADINHO - R\$ 815,63
Total CARTÃO 1111****3333 R\$ 1.234,56
Limite de crédito total:
R\$ 10.000,00
Próxima fatura
Data de corte: 05/12/2026
LOJA ONLINE (Parcela 10 de 10) R\$ 125,89
''';

// Pix no crédito (coluna Beneficiário, valor sem " - ") e cotação com 2 casas.
const interPixText = '''FULANO DE TAL
1111****2222 12/12/2026 R\$ 214,48
Despesas da fatura
CARTÃO 1111****3333
Data Movimentação Beneficiário Valor
24 de nov. 2026 PIX CRED A VISTA FULANO SOBRENOME R\$ 42,00
24 de nov. 2026 JUROS PIX CREDITO - R\$ 3,47
25 de nov. 2026 SERVICO GRINGO
Valor em dólar americano: \$ 10,00
Cotação do dólar americano: R\$ 5,50
- R\$ 55,00
28 de nov. 2026 PIX CRED PARCELADO (Parcela 01 de 04)
Principal (R\$ 11,43) + Juros (R\$ 3,00)
CICLANO BE R\$ 14,43
29 de nov. 2026 PIX CRED A VISTA CLINICA MEDICA R\$ 99,58
Limite de crédito total:
R\$ 10.000,00
''';

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));

  test('valores em formato brasileiro', () {
    expect(parseBrAmount('1.909,49'), 1909.49);
    expect(parseBrAmount('- 2.434,21'), -2434.21);
    expect(parseBrAmount('R\$ 10,00'), 10.0);
  });

  test('separa parcelas da descrição', () {
    expect(splitInstallment('Eletronicos - NuPay - 8/12'), ('Eletronicos - NuPay', 8, 12));
    expect(splitInstallment('Artigos Esportivos - Parcela 6/10'), ('Artigos Esportivos', 6, 10));
    expect(splitInstallment('LOJA ONLINE (Parcela 09 de 10)'), ('LOJA ONLINE', 9, 10));
    expect(splitInstallment('Loja 24/7'), ('Loja 24/7', null, null));
  });

  group('Nubank CSV', () {
    final st = NubankCsvParser.parse(nubankCsv);

    test('lê todas as linhas e classifica', () {
      expect(st.bank, 'Nubank');
      expect(st.items, hasLength(10));
      final kinds = {for (final i in st.items) i.description: i.kind};
      expect(kinds['Pagamento recebido'], ItemKind.payment);
      expect(kinds['Valor pendente do mês anterior'], ItemKind.carriedBalance);
      expect(kinds['Multa por fatura atrasada'], ItemKind.fee);
      expect(kinds['Estorno Loja'], ItemKind.refund);
      expect(kinds['Loja Exemplo'], ItemKind.purchase);
    });

    test('vencimento pelo nome do arquivo', () {
      expect(NubankCsvParser.dueDateFromFileName('Nubank_2026-12-02.csv'), DateTime(2026, 12, 2));
      expect(guessInvoiceMonth(st, fileName: 'Nubank_2026-12-02.csv', fallback: YearMonth(2000, 1)), YearMonth(2026, 12));
    });

    test('seleção padrão ignora pagamento, saldo anterior e estorno', () {
      final c = analyzeStatement(statement: st, invoiceMonth: YearMonth(2026, 12), cardId: 'nu', existing: []);
      final selected = c.where((x) => x.selected).map((x) => x.item.description).toList();
      expect(selected, isNot(contains('Pagamento recebido')));
      expect(selected, isNot(contains('Valor pendente do mês anterior')));
      expect(selected, isNot(contains('Estorno Loja')));
      expect(selected, hasLength(7));
      // Duas compras idênticas no mesmo dia continuam sendo duas.
      expect(c.where((x) => x.item.description == 'Transporte App').map((x) => x.key).toSet(), hasLength(2));
    });
  });

  group('Inter PDF (texto)', () {
    final st = InterStatementParser.parse(interText);

    test('detecta formato, vencimento e total', () {
      expect(InterStatementParser.looksLike(interText), isTrue);
      expect(st.dueDate, DateTime(2026, 11, 12));
      expect(st.total, 1234.56);
    });

    test('lê lançamentos de várias páginas, multilinha e ignora "Próxima fatura"', () {
      expect(st.items.map((i) => i.description).toList(), [
        'PAGAMENTO ON LINE',
        'LOJA ONLINE (Parcela 09 de 10)',
        'PAYPRO-CHARGE.COM',
        'SERVICO GRINGO',
        'IOF INTERNACIONAL',
        'MERCADINHO',
      ]);
      expect(st.items.first.amount, -3191.14);
      expect(st.items.first.kind, ItemKind.payment);
      expect(st.items[3].amount, 259.94);
      expect(st.items[1].cardSuffix, '3333');
    });

    test('soma dos selecionados bate com o total da fatura', () {
      final c = analyzeStatement(statement: st, invoiceMonth: st.dueMonth!, cardId: 'inter', existing: []);
      final sum = c.where((x) => x.selected).fold(0.0, (a, x) => a + x.item.amount);
      expect(sum, closeTo(1234.56, 0.001));
    });
  });

  group('Inter: Pix no crédito', () {
    final st = InterStatementParser.parse(interPixText);

    test('lê Pix à vista e parcelado sem confundir com a cotação', () {
      expect(st.items.map((i) => (i.description, i.amount)).toList(), [
        ('PIX CRED A VISTA FULANO SOBRENOME', 42.0),
        ('JUROS PIX CREDITO', 3.47),
        ('SERVICO GRINGO', 55.0),
        ('PIX CRED PARCELADO CICLANO BE (Parcela 01 de 04)', 14.43),
        ('PIX CRED A VISTA CLINICA MEDICA', 99.58),
      ]);
      final parc = st.items[3];
      expect((parc.baseDescription, parc.installment, parc.installments), ('PIX CRED PARCELADO CICLANO BE', 1, 4));
      expect(st.items.every((i) => i.kind == ItemKind.purchase), isTrue);
    });

    test('soma bate com o total da fatura', () {
      final c = analyzeStatement(statement: st, invoiceMonth: st.dueMonth!, cardId: 'inter', existing: []);
      expect(c.where((x) => x.selected).fold(0.0, (a, x) => a + x.item.amount), closeTo(214.48, 0.001));
    });
  });

  test('remove preenchimento antes do %PDF-', () {
    final bytes = [...List.filled(100, 0), ...'%PDF-1.7 resto'.codeUnits];
    expect(String.fromCharCodes(trimPdfPrefix(bytes)).startsWith('%PDF-1.7'), isTrue);
    expect(() => trimPdfPrefix([0, 1, 2]), throwsA(isA<StatementFormatException>()));
  });

  group('importação', () {
    final card = CreditCard(id: 'inter', name: 'Inter', closingDay: 5, dueDay: 12, color: 0);

    test('gera gastos sem categoria no mês da fatura, com parcelas futuras', () {
      final st = InterStatementParser.parse(interText);
      final inv = st.dueMonth!;
      final c = analyzeStatement(statement: st, invoiceMonth: inv, cardId: card.id, existing: []);
      var n = 0;
      final expenses = buildExpenses(candidates: c, cardId: card.id, bank: 'Inter', invoiceMonth: inv, newId: () => 'e${n++}');
      expect(expenses, hasLength(5));
      expect(expenses.every((e) => e.isUncategorized && e.group == ExpenseGroup.variable), isTrue);

      final parcel = expenses.firstWhere((e) => e.description == 'LOJA ONLINE');
      expect(parcel.installments, 10);
      expect(occurrenceIn(parcel, YearMonth(2026, 11), card)!.installmentLabel, '9/10');
      expect(occurrenceIn(parcel, YearMonth(2026, 12), card)!.installmentLabel, '10/10');
      expect(occurrenceIn(parcel, YearMonth(2027, 1), card), isNull);

      // Todos contam na fatura de novembro, independentemente do fechamento configurado.
      final data = AppData(cards: [card], expenses: expenses);
      final g = FinanceCalculator(data).month(YearMonth(2026, 11)).variable;
      expect(g.orphans.fold(0.0, (a, o) => a + o.amount), closeTo(1234.56, 0.001));
    });

    test('reimportar a mesma fatura ou a seguinte não duplica parcelas', () {
      final st = InterStatementParser.parse(interText);
      final c1 = analyzeStatement(statement: st, invoiceMonth: YearMonth(2026, 11), cardId: 'inter', existing: []);
      final existing = buildExpenses(candidates: c1, cardId: 'inter', bank: 'Inter', invoiceMonth: YearMonth(2026, 11), newId: () => 'x');

      final again = analyzeStatement(statement: st, invoiceMonth: YearMonth(2026, 11), cardId: 'inter', existing: existing);
      expect(again.where((x) => x.status == ImportStatus.ready), isEmpty);

      // Fatura seguinte com a parcela 10/10 da mesma compra.
      const next = '''1111****2222 12/12/2026 R\$125,89
Despesas da fatura
CARTÃO 1111****3333
16 de fev. 2026 LOJA ONLINE (Parcela 10 de 10) - R\$ 125,89
''';
      final st2 = InterStatementParser.parse(next);
      final c2 = analyzeStatement(statement: st2, invoiceMonth: st2.dueMonth!, cardId: 'inter', existing: existing);
      expect(c2.single.status, ImportStatus.duplicate);
      expect(c2.single.selected, isFalse);
    });
  });
}
