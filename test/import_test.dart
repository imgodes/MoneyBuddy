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

/// Fatura fictícia do Itaú, no mesmo layout do texto extraído do PDF.
const itauText = '''Local de Pagamento
Data de Vencimento
05/01/2027
R\$ 1.150,00
Banco Itaú S.A. 341-7
Resumo da fatura em R\$
Total da fatura anterior 0,00
 Pagamentos efetuados -300,00
Lançamentos atuais 1.450,00
Total desta fatura 1.150,00
Titular FULANO DE TAL
Cartão 1234.XXXX.XXXX.9876
Postagem: 28/12/2026
Vencimento: 05/01/2027
Emissão: 28/12/2026
Pagamentos efetuados
DATA VALOR EM R\$
10/12 Pagamento via conta -300,00
Total dos pagamentos -300,00
Lançamentos: compras e saques
FULANO TAL
DATA ESTABELECIMENTO VALOR EM R\$
15/10 LOJA EXEMPLO 03/10 120,00
outros
20/12 MERCADO DO BAIRRO 230,50
supermercado SAO PAULO
21/12 APP DE TRANSPORTE 18,90
transporte Sao Paulo
continua...
Lançamentos: compras e saques
DATA ESTABELECIMENTO VALOR EM R\$
22/12 ESTORNO LOJA -20,00
outros SAO PAULO
Lançamentos no cartão 349,40
BELTRANA DE TAL
DATA ESTABELECIMENTO VALOR EM R\$
18/12 FARMACIA CENTRAL 89,90
saúde SAO PAULO
19/12 CURSO ONLINE 01/02 500,00
educação SAO PAULO
Lançamentos no cartão 589,90
Lançamentos internacionais
FULANO TAL
DATA ESTABELECIMENTO US\$ R\$
12/12 JOGO DIGITAL 59,50
10,00 USD 10,00
Dólar de Conversão R\$ 5,95
Total transações inter. em R\$ 59,50
Repasse de IOF em R\$ 2,08
Total lançamentos inter. em R\$ 61,58
Lançamentos: produtos e serviços
DATA PRODUTOS/SERVIÇOS VALOR EM R\$
27/12 PIX FULANO 449,12
Principal (R\$ 440,00) + Juros (R\$ 9,12)
Lançamentos produtos e serviços 449,12
Total dos lançamentos atuais 1.450,00
Compras parceladas - próximas faturas
DATA ESTABELECIMENTO VALOR EM R\$
15/10 LOJA EXEMPLO 04/10 120,00
19/12 CURSO ONLINE 02/02 500,00
Próxima fatura 620,00
Limites de crédito Valor em R\$
Limite total de crédito 5.000,00
Encargos cobrados nesta fatura
Juros do rotativo 15,49 % 0,00
''';

const mercadoPagoText = '''FULANA DE TAL
Emitida em: 06/11/2026
Olá, Fulana
Essa é sua fatura de novembro
Total a pagar
R\$ 199,90
Vence em
10/11/2026
Limite total
R\$ 1.000,00
Resumo da fatura
Consumos de 06/10 a 05/11 R\$ 182,90
Total R\$ 199,90
Pague sua fatura pelo app Mercado Pago
FULANA DE TAL
Vencimento: 10/11/2026
Detalhes de consumo
Movimentações na fatura
Data Movimentações Valor em R\$
23/10 Pagamento da fatura de outubro/2026 R\$ 300,00
06/11 Juros do rotativo R\$ 10,00
06/11 Multa por atraso R\$ 5,00
06/11 IOF do rotativo R\$ 1,50
06/11 Juros de mora R\$ 0,50
Cartão Visa [************1111]
Data Movimentações Valor em R\$
23/10 ACADEMIA EXEMPLO R\$ 50,00
26/10 ASSINATURA STREAMING R\$ 12,90
01/08 LOJA ONLINE Parcela 4 de 4 R\$ 20,00
Total R\$ 82,90
Cartão Visa [************2222]
Data Movimentações Valor em R\$
30/10 FARMACIA CENTRAL R\$ 100,00
Total R\$ 100,00
FULANA DE TAL
Vencimento: 10/11/2026
Parcele a fatura do seu Cartão de Crédito Mercado Pago
1 + [4]x R\$ 60,00
Seu cartão de crédito
Datas importantes
Melhor dia de compra 06/11/2026
Fechamento da fatura 05/11/2026
Próximo fechamento 05/12/2026
Compras parceladas R\$ 0,00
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

  group('Itaú PDF (texto)', () {
    final st = ItauStatementParser.parse(itauText);

    test('detecta o formato sem confundir com o Inter', () {
      expect(ItauStatementParser.looksLike(itauText), isTrue);
      expect(InterStatementParser.looksLike(itauText), isFalse);
      expect(ItauStatementParser.looksLike(interText), isFalse);
      expect(st.bank, 'Itaú');
      expect(st.dueDate, DateTime(2027, 1, 5));
      expect(st.total, 1450);
    });

    test('lê todas as seções e ignora as parcelas das próximas faturas', () {
      expect(st.items.map((i) => i.description), [
        'Pagamento via conta',
        'LOJA EXEMPLO 03/10',
        'MERCADO DO BAIRRO',
        'APP DE TRANSPORTE',
        'ESTORNO LOJA',
        'FARMACIA CENTRAL',
        'CURSO ONLINE 01/02',
        'JOGO DIGITAL',
        'Repasse de IOF (compras internacionais)',
        'PIX FULANO',
      ]);
      final byDesc = {for (final i in st.items) i.description: i};
      expect(byDesc['Pagamento via conta']!.kind, ItemKind.payment);
      expect(byDesc['ESTORNO LOJA']!.kind, ItemKind.refund);
      expect(byDesc['Repasse de IOF (compras internacionais)']!.kind, ItemKind.fee);
      expect(byDesc['JOGO DIGITAL']!.amount, 59.5);
      final loja = byDesc['LOJA EXEMPLO 03/10']!;
      expect((loja.baseDescription, loja.installment, loja.installments), ('LOJA EXEMPLO', 3, 10));
    });

    test('ano dos lançamentos vem da emissão (dezembro e outubro de 2026, numa fatura que vence em 2027)', () {
      final byDesc = {for (final i in st.items) i.description: i};
      expect(byDesc['LOJA EXEMPLO 03/10']!.date, DateTime(2026, 10, 15));
      expect(byDesc['PIX FULANO']!.date, DateTime(2026, 12, 27));
    });

    test('final do cartão só nos lançamentos do titular', () {
      final byDesc = {for (final i in st.items) i.description: i};
      expect(byDesc['MERCADO DO BAIRRO']!.cardSuffix, '9876');
      expect(byDesc['ESTORNO LOJA']!.cardSuffix, '9876');
      expect(byDesc['FARMACIA CENTRAL']!.cardSuffix, isNull);
      expect(byDesc['JOGO DIGITAL']!.cardSuffix, '9876');
    });

    test('soma dos lançamentos atuais bate com o total', () {
      final current = st.items.where((i) => i.kind != ItemKind.payment).fold(0.0, (s, i) => s + i.amount);
      expect(current, closeTo(st.total!, 0.001));
      final selected = st.items.where((i) => i.selectedByDefault).fold(0.0, (s, i) => s + i.amount);
      expect(selected, closeTo(1470, 0.001)); // sem o estorno, que vem desmarcado
    });
  });

  group('Mercado Pago PDF (texto)', () {
    final st = MercadoPagoStatementParser.parse(mercadoPagoText);

    test('detecta o formato sem confundir com Inter e Itaú', () {
      expect(MercadoPagoStatementParser.looksLike(mercadoPagoText), isTrue);
      expect(InterStatementParser.looksLike(mercadoPagoText), isFalse);
      expect(ItauStatementParser.looksLike(mercadoPagoText), isFalse);
      expect(MercadoPagoStatementParser.looksLike(itauText), isFalse);
      expect(st.bank, 'Mercado Pago');
      expect(st.dueDate, DateTime(2026, 11, 10));
      expect(st.closingDate, DateTime(2026, 11, 5));
      expect(st.total, 199.9);
    });

    test('lê pagamento, encargos e as compras de cada cartão', () {
      expect(st.items.map((i) => (i.description, i.amount, i.kind)).toList(), [
        ('Pagamento da fatura de outubro/2026', -300.0, ItemKind.payment),
        ('Juros do rotativo', 10.0, ItemKind.fee),
        ('Multa por atraso', 5.0, ItemKind.fee),
        ('IOF do rotativo', 1.5, ItemKind.fee),
        ('Juros de mora', 0.5, ItemKind.fee),
        ('ACADEMIA EXEMPLO', 50.0, ItemKind.purchase),
        ('ASSINATURA STREAMING', 12.9, ItemKind.purchase),
        ('LOJA ONLINE Parcela 4 de 4', 20.0, ItemKind.purchase),
        ('FARMACIA CENTRAL', 100.0, ItemKind.purchase),
      ]);
      final byDesc = {for (final i in st.items) i.description: i};
      expect(byDesc['Juros do rotativo']!.cardSuffix, isNull);
      expect(byDesc['ACADEMIA EXEMPLO']!.cardSuffix, '1111');
      expect(byDesc['FARMACIA CENTRAL']!.cardSuffix, '2222');
      final loja = byDesc['LOJA ONLINE Parcela 4 de 4']!;
      expect((loja.baseDescription, loja.installment, loja.installments), ('LOJA ONLINE', 4, 4));
      expect(loja.date, DateTime(2026, 8, 1));
      expect(byDesc['ACADEMIA EXEMPLO']!.date, DateTime(2026, 10, 23));
    });

    test('soma dos selecionados bate com o total da fatura', () {
      final c = analyzeStatement(statement: st, invoiceMonth: st.dueMonth!, cardId: 'mp', existing: []);
      expect(c.where((x) => x.selected).fold(0.0, (a, x) => a + x.item.amount), closeTo(199.9, 0.001));
    });

    test('estorno e virada de ano', () {
      final jan = MercadoPagoStatementParser.parse('''Emitida em: 06/01/2027
Vencimento: 10/01/2027
Movimentações na fatura
06/01 Estorno de tarifa R\$ 9,90
Cartão Visa [************1111]
28/12 LOJA EXEMPLO R\$ 40,00
29/12 LOJA EXEMPLO - R\$ 15,00
Fechamento da fatura 05/01/2027
Mercado Pago
''');
      expect(jan.items.map((i) => (i.date, i.amount, i.kind)).toList(), [
        (DateTime(2027, 1, 6), -9.9, ItemKind.refund),
        (DateTime(2026, 12, 28), 40.0, ItemKind.purchase),
        (DateTime(2026, 12, 29), -15.0, ItemKind.refund),
      ]);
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
