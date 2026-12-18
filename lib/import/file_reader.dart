import 'dart:convert';
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

import 'bank_statement.dart';
import 'statement_parser.dart';
import 'xlsx_reader.dart';

/// Extrato de conta (CSV do Santander), ou null se o arquivo não for um extrato conhecido.
BankStatement? readBankStatement(String fileName, Uint8List bytes) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.pdf') || lower.endsWith('.xlsx') || looksLikeZip(bytes)) return null;
  final text = utf8.decode(bytes, allowMalformed: true);
  if (SantanderCsvParser.looksLike(text)) return SantanderCsvParser.parse(text);
  return null;
}

/// Lê um arquivo de fatura (CSV, PDF ou planilha .xlsx) e detecta o banco.
Future<ParsedStatement> readStatement(String fileName, Uint8List bytes) async {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.xlsx') || looksLikeZip(bytes)) {
    final List<List<String>> rows;
    try {
      rows = readXlsxRows(bytes);
    } on FormatException catch (e) {
      throw StatementFormatException('Não deu para ler a planilha: ${e.message}.');
    }
    if (ItauXlsxParser.looksLike(rows)) return ItauXlsxParser.parse(rows);
    throw StatementFormatException('Planilha não reconhecida. Suportado: lançamentos do Itaú (.xlsx).');
  }
  final isPdf = lower.endsWith('.pdf') || _containsPdfSignature(bytes);

  if (!isPdf) {
    final text = utf8.decode(bytes, allowMalformed: true);
    if (NubankCsvParser.looksLike(text)) return NubankCsvParser.parse(text);
    throw StatementFormatException(
      'Formato de CSV não reconhecido. Suportado: fatura do Nubank (date,title,amount) e extrato do Santander.',
    );
  }

  final text = await extractPdfText(Uint8List.fromList(trimPdfPrefix(bytes)));
  if (InterStatementParser.looksLike(text)) return InterStatementParser.parse(text);
  if (ItauStatementParser.looksLike(text)) return ItauStatementParser.parse(text);
  if (MercadoPagoStatementParser.looksLike(text)) return MercadoPagoStatementParser.parse(text);
  throw StatementFormatException('PDF não reconhecido. Suportado: faturas do Inter, do Itaú e do Mercado Pago.');
}

bool _containsPdfSignature(Uint8List bytes) {
  try {
    trimPdfPrefix(bytes);
    return true;
  } catch (_) {
    return false;
  }
}

bool _pdfReady = false;

Future<String> extractPdfText(Uint8List data) async {
  if (!_pdfReady) {
    await pdfrxFlutterInitialize();
    _pdfReady = true;
  }
  final doc = await PdfDocument.openData(data);
  try {
    final sb = StringBuffer();
    for (final page in doc.pages) {
      final t = await page.loadText();
      if (t != null) sb.writeln(t.fullText);
    }
    return sb.toString();
  } finally {
    await doc.dispose();
  }
}
