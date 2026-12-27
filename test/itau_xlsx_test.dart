// Planilha fictícia no formato do "Demonstrativo de Lançamentos" do Itaú.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:money_buddy/data/app_state.dart';
import 'package:money_buddy/import/file_reader.dart';
import 'package:money_buddy/import/importer.dart';
import 'package:money_buddy/import/statement_parser.dart';
import 'package:money_buddy/import/xlsx_reader.dart';
import 'package:money_buddy/main.dart';
import 'package:money_buddy/models/models.dart';
import 'package:money_buddy/screens/import_screen.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:money_buddy/utils/month.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Monta um .xlsx mínimo: textos em sharedStrings, números e datas (série do Excel) como valores.
Uint8List buildXlsx(List<List<Object?>> rows) {
  final shared = <String>[];
  String col(int i) => String.fromCharCode(65 + i);
  String esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
  final sb = StringBuffer('<?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="x"><sheetData>');
  for (var r = 0; r < rows.length; r++) {
    sb.write('<row r="${r + 1}">');
    for (var c = 0; c < rows[r].length; c++) {
      final v = rows[r][c];
      final ref = '${col(c)}${r + 1}';
      if (v == null) {
        sb.write('<c r="$ref" s="3"/>');
      } else if (v is num) {
        sb.write('<c r="$ref" s="4"><v>$v</v></c>');
      } else {
        shared.add(v as String);
        sb.write('<c r="$ref" s="2" t="s"><v>${shared.length - 1}</v></c>');
      }
    }
    sb.write('</row>');
  }
  sb.write('</sheetData></worksheet>');
  final ss = StringBuffer('<sst>');
  for (final s in shared) {
    ss.write('<si><t xml:space="preserve">${esc(s)}</t></si>');
  }
  ss.write('</sst>');
  final files = {
    'xl/workbook.xml': '<workbook><sheets><sheet name="Lançamentos" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
        '<Relationships><Relationship Id="rId1" Type="worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
    'xl/worksheets/sheet1.xml': sb.toString(),
    'xl/sharedStrings.xml': ss.toString(),
  };
  final archive = Archive();
  files.forEach((name, content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(name, bytes.length, bytes));
  });
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

int serial(DateTime d) => d.difference(DateTime(1899, 12, 30)).inDays;

const header = ['Data', 'Lançamento', 'Parcelamento', 'Valor', 'Titularidade', 'Nome', 'Tipo do cartão', 'Número final'];

List<Object?> row(
  DateTime? d,
  String desc,
  num value, {
  String parcel = '',
  String suffix = '****9876',
  String holder = 'Titular',
}) => [null, d == null ? null : serial(d), desc, parcel, value, holder, 'FULANO DE TAL', 'Cartão virtual', suffix];

List<List<Object?>> openBill({bool withCoffee = true}) => [
  [],
  [null, null, null, null, null, 'Importante: a fatura oficial estará disponível na data de fechamento, em 26/12/2026.'],
  [null, 'Demonstrativo de Lançamentos'],
  [null, 'Fatura Aberta - Janeiro/2027', null, null, null, 'Valor (parcial)', null, null, 'Vencimento'],
  [null, null, null, null, null, 999.99, null, null, serial(DateTime(2027, 1, 2))],
  [null, 'Lançamentos'],
  [null, ...header],
  [null, null, 'Valor da fatura anterior', null, 1500],
  row(DateTime(2026, 12, 10), 'PAGAMENTO COM SALDO', -100),
  row(DateTime(2026, 12, 9), 'DL          *UberRidesSao PauloBRA', 18.5),
  row(DateTime(2026, 12, 8), 'APP JOGOS*LOJAIrvineUSA', 50),
  row(DateTime(2026, 12, 8), 'IOF INTERNACIONAL - APP JOGOS*LOJAIrvineUSA', 1.75),
  if (withCoffee) row(DateTime(2026, 12, 5), 'CAFE DA ESQUINASAO PAULOBRA', 12, suffix: '****1111', holder: 'Adicional'),
  row(DateTime(2026, 12, 3), 'MERCADO BOMSAO PAULOBRA', 230.4),
  row(DateTime(2026, 10, 6), 'LOJA EXEMPLO', 120, parcel: 'Parcela 3 de 10'),
  row(DateTime(2026, 12, 1), 'ESTORNO LOJA X', -20),
  [],
  [null, null, 'Subtotal   ', null, 999.99],
  [null, 'Mais informações: texto qualquer'],
];

void main() {
  setUpAll(() async {
    Intl.defaultLocale = 'pt_BR';
    await initializeDateFormatting('pt_BR');
  });

  test('lê células de texto, número, vazias e colunas puladas', () {
    final rows = readXlsxRows(
      buildXlsx([
        ['a', null, 3.5],
        [],
        [null, 'b & c'],
      ]),
    );
    expect(rows[0], ['a', '', '3.5']);
    expect(rows[1], isEmpty);
    expect(rows[2], ['', 'b & c']);
    expect(excelDate(46389), DateTime(2027, 1, 2));
    expect(
      looksLikeZip(
        buildXlsx([
          ['x'],
        ]),
      ),
      isTrue,
    );
  });

  group('Itaú planilha (fatura aberta)', () {
    final st = ItauXlsxParser.parse(readXlsxRows(buildXlsx(openBill())));

    test('cabeçalho: aberta, vencimento e fechamento', () {
      expect(st.bank, 'Itaú');
      expect(st.isOpen, isTrue);
      expect(st.dueDate, DateTime(2027, 1, 2));
      expect(st.closingDate, DateTime(2026, 12, 26));
      expect(st.dueMonth, YearMonth(2027, 1));
    });

    test('tipos, parcelas, final do cartão e espaços extras', () {
      final by = {for (final i in st.items) i.baseDescription: i};
      expect(by['Valor da fatura anterior']!.kind, ItemKind.carriedBalance);
      expect(by['PAGAMENTO COM SALDO']!.kind, ItemKind.payment);
      expect(by['ESTORNO LOJA X']!.kind, ItemKind.refund);
      expect(by['IOF INTERNACIONAL - APP JOGOS*LOJAIrvineUSA']!.kind, ItemKind.fee);
      expect(by['DL *UberRidesSao PauloBRA']!.amount, 18.5);
      expect(by['DL *UberRidesSao PauloBRA']!.date, DateTime(2026, 12, 9));
      final loja = by['LOJA EXEMPLO']!;
      expect((loja.installment, loja.installments, loja.description), (3, 10, 'LOJA EXEMPLO 03/10'));
      expect(by['CAFE DA ESQUINASAO PAULOBRA']!.cardSuffix, '1111');
      expect(st.items.length, 9); // para no "Subtotal"
      final purchases = st.items.where((i) => i.selectedByDefault).fold(0.0, (a, i) => a + i.amount);
      expect(purchases, closeTo(18.5 + 50 + 1.75 + 12 + 230.4 + 120, 0.001));
    });

    test('readStatement reconhece o .xlsx', () async {
      final r = await readStatement('Fatura_Itau.xlsx', buildXlsx(openBill()));
      expect(r.isOpen, isTrue);
      await expectLater(
        readStatement(
          'outra.xlsx',
          buildXlsx([
            ['Nada a ver'],
          ]),
        ),
        throwsA(isA<StatementFormatException>()),
      );
    });
  });

  group('mesclagem com o que já existe', () {
    final card = CreditCard(id: 'itau', name: 'Itaú', closingDay: 26, dueDay: 2, color: 0);
    final inv = YearMonth(2027, 1);
    var n = 0;
    String id() => 'e${n++}';

    List<Expense> importAll(ParsedStatement st, List<Expense> existing) {
      final c = analyzeStatement(statement: st, invoiceMonth: inv, cardId: card.id, existing: existing, cards: [card]);
      return buildExpenses(candidates: c, cardId: card.id, bank: st.bank, invoiceMonth: inv, newId: id);
    }

    test('descrições parecidas', () {
      expect(similarDescription('DL *UberRides', 'DL *UberRidesSao PauloBRA'), isTrue);
      expect(similarDescription('Uber', 'DL *UberRidesSao PauloBRA'), isTrue);
      expect(similarDescription('MERCADO BOM', 'MERCADO BOMSAO PAULOBRA'), isTrue);
      expect(similarDescription('Farmácia', 'MERCADO BOMSAO PAULOBRA'), isFalse);
    });

    test('reimportar a planilha aberta (com lançamentos novos) só traz os novos', () {
      final first = ItauXlsxParser.parse(readXlsxRows(buildXlsx(openBill(withCoffee: false))));
      final existing = importAll(first, []);
      final later = ItauXlsxParser.parse(readXlsxRows(buildXlsx(openBill())));
      final c = analyzeStatement(statement: later, invoiceMonth: inv, cardId: card.id, existing: existing, cards: [card]);
      final ready = c.where((x) => x.selected).map((x) => x.item.description);
      expect(ready, ['CAFE DA ESQUINASAO PAULOBRA']);
      expect(c.where((x) => x.status == ImportStatus.duplicate).length, existing.length);
    });

    test('fatura fechada (PDF) depois da planilha: reconhece, não duplica, e aponta o que sumiu', () {
      final existing = importAll(ItauXlsxParser.parse(readXlsxRows(buildXlsx(openBill()))), []);
      // No PDF: descrições mais curtas, uma data um dia depois, IOF somado e o café cancelado.
      pdfItem(String d, double v, DateTime date, {ItemKind kind = ItemKind.purchase, int? i, int? n}) => StatementItem(
        date: date,
        description: i == null ? d : '$d 0$i/$n',
        baseDescription: d,
        amount: v,
        kind: kind,
        installment: i,
        installments: n,
      );
      final pdf = ParsedStatement(
        bank: 'Itaú',
        dueDate: DateTime(2027, 1, 2),
        items: [
          pdfItem('DL *UberRides', 18.5, DateTime(2026, 12, 10)),
          pdfItem('APP JOGOS*LOJA', 50, DateTime(2026, 12, 8)),
          pdfItem('MERCADO BOM', 230.4, DateTime(2026, 12, 3)),
          pdfItem('LOJA EXEMPLO', 120, DateTime(2026, 10, 6), i: 3, n: 10),
          pdfItem('Repasse de IOF (compras internacionais)', 1.75, DateTime(2026, 12, 20), kind: ItemKind.fee),
        ],
      );
      final c = analyzeStatement(statement: pdf, invoiceMonth: inv, cardId: card.id, existing: existing, cards: [card]);
      final status = {for (final x in c) x.item.baseDescription: x.status};
      expect(status['DL *UberRides'], ImportStatus.existing);
      expect(status['APP JOGOS*LOJA'], ImportStatus.existing);
      expect(status['MERCADO BOM'], ImportStatus.existing);
      // Parcelado com a mesma descrição base: a chave é a mesma, então é reconhecido direto.
      expect(status['LOJA EXEMPLO'], ImportStatus.duplicate);
      // O IOF somado do PDF entra como novo; o IOF por compra da planilha fica entre os que sumiram.
      expect(status['Repasse de IOF (compras internacionais)'], ImportStatus.ready);
      expect(c.where((x) => x.selected).map((x) => x.item.baseDescription), ['Repasse de IOF (compras internacionais)']);
      expect(c.where((x) => x.merges).length, 3);

      final missing = missingFromStatement(candidates: c, existing: existing, invoiceMonth: inv, cardId: card.id, cards: [card]);
      expect(missing.map((e) => e.description), ['IOF INTERNACIONAL - APP JOGOS*LOJAIrvineUSA', 'CAFE DA ESQUINASAO PAULOBRA']);
    });

    test('reconhece gasto lançado à mão (outra descrição, mesmo valor e data) e permite importar mesmo assim', () {
      final manual = Expense(
        id: 'manual',
        description: 'Supermercado',
        group: ExpenseGroup.variable,
        categoryId: 'mercado',
        amount: 230.4,
        date: DateTime(2026, 12, 4),
        cardId: card.id,
      );
      final st = ItauXlsxParser.parse(readXlsxRows(buildXlsx(openBill())));
      final c = analyzeStatement(statement: st, invoiceMonth: inv, cardId: card.id, existing: [manual], cards: [card]);
      final m = c.singleWhere((x) => x.item.baseDescription.startsWith('MERCADO'));
      expect(m.status, ImportStatus.existing);
      expect(m.match!.id, 'manual');
      expect(m.statusLabel, 'Já lançado');
      expect(
        buildExpenses(candidates: c, cardId: card.id, bank: 'Itaú', invoiceMonth: inv, newId: id).any((e) => e.amount == 230.4),
        isFalse,
      );
      m.selected = true; // o usuário diz que é outra compra
      expect(m.statusLabel, 'Novo (mesmo assim)');
      expect(
        buildExpenses(candidates: c, cardId: card.id, bank: 'Itaú', invoiceMonth: inv, newId: id).any((e) => e.amount == 230.4),
        isTrue,
      );
      // Lançamento à mão em outro cartão não é confundido.
      final other = analyzeStatement(
        statement: st,
        invoiceMonth: inv,
        cardId: card.id,
        existing: [manual..cardId = 'nu'],
        cards: [card],
      );
      expect(other.where((x) => x.status == ImportStatus.existing), isEmpty);
    });

    test('mesclar guarda a chave da fatura e o mês de vencimento no gasto existente', () async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await s.load();
      s.finishOnboarding(); // pula o assistente inicial
      s.updateFirstSteps(tipsOff: true); // e os balões do tour
      s.addExpenses([
        Expense(
          id: 'm',
          description: 'Uber',
          group: ExpenseGroup.variable,
          categoryId: 'x',
          amount: 18.5,
          date: DateTime(2026, 12, 9),
          cardId: card.id,
        ),
      ]);
      s.completeFromStatement([(expenseId: 'm', importKey: 'k1', dueMonth: inv)]);
      final e = s.data.expenses.single;
      expect((e.importKey, e.chargeStart), ('k1', inv));
      expect(e.categoryId, 'x'); // a categoria escolhida pela pessoa fica
    });
  });

  testWidgets('Resumo compara a fatura com o limite de gasto do cartão', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.updateFirstSteps(tipsOff: true); // e os balões do tour
    final ym = YearMonth.now();
    s.upsertCard(CreditCard(id: 'a', name: 'Cartão A', closingDay: 28, dueDay: 28, color: 0xFF5C6BC0, spendLimit: 500));
    s.upsertCard(CreditCard(id: 'b', name: 'Cartão B', closingDay: 28, dueDay: 28, color: 0xFF00A868, spendLimit: 100));
    s.addExpenses([
      Expense(
        id: 'x',
        description: 'Compra',
        group: ExpenseGroup.variable,
        categoryId: 'c',
        amount: 400,
        date: ym.firstDay,
        cardId: 'a',
        chargeStart: ym,
      ),
      Expense(
        id: 'y',
        description: 'Outra',
        group: ExpenseGroup.variable,
        categoryId: 'c',
        amount: 130,
        date: ym.firstDay,
        cardId: 'b',
        chargeStart: ym,
      ),
    ]);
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
    expect(find.textContaining('Gastou R\$ 400,00 de R\$ 500,00 (80%)'), findsOneWidget);
    expect(find.textContaining('restam R\$ 100,00'), findsOneWidget);
    expect(find.textContaining('30,00 acima do limite'), findsOneWidget);
    expect(find.text('Cartões com limite'), findsOneWidget);
    expect(find.textContaining('Gastou R\$ 530,00 de R\$ 600,00'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('tela de importação mescla, aponta o que sumiu e aplica', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.finishOnboarding(); // pula o assistente inicial
    s.updateFirstSteps(tipsOff: true); // e os balões do tour
    s.upsertCard(CreditCard(id: 'itau', name: 'Itaú', closingDay: 26, dueDay: 2, color: 0xFFEC7000));
    s.addExpenses([
      // Lançado à mão antes de importar.
      Expense(
        id: 'manual',
        description: 'Supermercado',
        group: ExpenseGroup.variable,
        categoryId: 'mercado',
        amount: 230.4,
        date: DateTime(2026, 12, 3),
        cardId: 'itau',
      ),
      // Importado de uma planilha anterior, mas a compra foi cancelada.
      Expense(
        id: 'old',
        description: 'COMPRA CANCELADA',
        group: ExpenseGroup.variable,
        categoryId: Expense.uncategorized,
        amount: 77,
        date: DateTime(2026, 12, 2),
        cardId: 'itau',
        chargeStart: YearMonth(2027, 1),
        importKey: 'one|itau|compra cancelada|2026-12-02|7700',
      ),
    ]);
    final st = ItauXlsxParser.parse(readXlsxRows(buildXlsx(openBill())));
    String? result;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async =>
                      result = await Navigator.of(context)
                          .push<String>(MaterialPageRoute(builder: (_) => ImportScreen(preloaded: ('Fatura_Itau.xlsx', st)))),
                  child: const Text('abrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Fatura aberta (fecha em 26/12/2026)'), findsOneWidget);
    expect(find.textContaining('Já está no app como "Supermercado"'), findsOneWidget);
    expect(find.text('Sumiu desta fatura'), findsOneWidget);
    expect(find.text('COMPRA CANCELADA'), findsOneWidget);
    await tester.ensureVisible(find.text('Excluir lançamento'));
    await tester.tap(find.text('Excluir lançamento'));
    await tester.pumpAndSettle();
    expect(find.text('Será excluído'), findsOneWidget);
    await tester.tap(find.textContaining('Importar 5 lançamentos'));
    await tester.pumpAndSettle();

    expect(s.data.expenses.where((e) => e.amount == 230.4).length, 1);
    final manual = s.data.expenses.singleWhere((e) => e.id == 'manual');
    expect(manual.importKey, isNotNull);
    expect(manual.categoryId, 'mercado');
    expect(s.data.expenses.any((e) => e.id == 'old'), isFalse);
    expect(result, contains('1 já estava no app'));
    expect(result, contains('1 excluído por não estar mais na fatura'));
    await tester.pump(const Duration(seconds: 5));
  });

  test('limite de gasto é opcional e vai e volta no JSON', () {
    final c = CreditCard(id: 'a', name: 'A', closingDay: 1, dueDay: 8, color: 0, spendLimit: 750.5);
    expect(CreditCard.fromJson(c.toJson()).spendLimit, 750.5);
    final none = CreditCard(id: 'a', name: 'A', closingDay: 1, dueDay: 8, color: 0);
    expect(none.toJson().containsKey('spendLimit'), isFalse);
    expect(CreditCard.fromJson(none.toJson()).spendLimit, isNull);
  });
}
