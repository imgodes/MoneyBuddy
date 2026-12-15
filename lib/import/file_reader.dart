import 'dart:convert';
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

import 'statement_parser.dart';

/// Lê um arquivo de fatura (CSV ou PDF) e detecta o banco.
Future<ParsedStatement> readStatement(String fileName, Uint8List bytes) async {
  final lower = fileName.toLowerCase();
  final isPdf = lower.endsWith('.pdf') || _containsPdfSignature(bytes);

  if (!isPdf) {
    final text = utf8.decode(bytes, allowMalformed: true);
    if (NubankCsvParser.looksLike(text)) return NubankCsvParser.parse(text);
    throw StatementFormatException('Formato de CSV não reconhecido. Suportado: Nubank (date,title,amount).');
  }

  final text = await extractPdfText(Uint8List.fromList(trimPdfPrefix(bytes)));
  if (InterStatementParser.looksLike(text)) return InterStatementParser.parse(text);
  if (ItauStatementParser.looksLike(text)) return ItauStatementParser.parse(text);
  throw StatementFormatException('PDF não reconhecido. Suportado: faturas do Inter e do Itaú.');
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
