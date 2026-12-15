// Leitura mínima de planilhas .xlsx (só a primeira aba, só os valores das células).
//
// Um .xlsx é um zip com XML dentro. Os textos ficam em xl/sharedStrings.xml e as células em
// xl/worksheets/sheet1.xml. Datas vêm como número de dias desde 30/12/1899 (veja [excelDate]).

import 'dart:convert';

import 'package:archive/archive.dart';

/// Arquivo começa com a assinatura de zip ("PK\x03\x04")?
bool looksLikeZip(List<int> bytes) =>
    bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04;

/// Linhas da primeira aba; cada linha é a lista de células por coluna (A = 0), vazias como ''.
List<List<String>> readXlsxRows(List<int> bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const FormatException('Arquivo .xlsx inválido');
  }
  String? text(String name) {
    final f = zip.findFile(name);
    return f == null ? null : utf8.decode(f.content, allowMalformed: true);
  }

  final sheetName = _firstSheet(text) ?? 'xl/worksheets/sheet1.xml';
  final sheet = text(sheetName);
  if (sheet == null) throw const FormatException('Planilha vazia');
  final shared = _sharedStrings(text('xl/sharedStrings.xml'));

  final rows = <List<String>>[];
  for (final r in _row.allMatches(sheet)) {
    final rowNumber = int.tryParse(_attr(r.group(1)!, 'r') ?? '') ?? rows.length + 1;
    final cells = <String>[];
    for (final c in _cell.allMatches(r.group(2) ?? '')) {
      final attrs = c.group(1)!;
      final body = c.group(2) ?? '';
      final ref = _attr(attrs, 'r');
      final col = ref == null ? cells.length : _column(ref);
      final type = _attr(attrs, 't');
      final v = _v.firstMatch(body)?.group(1);
      final value = switch (type) {
        's' => v == null ? '' : (shared.elementAtOrNull(int.tryParse(v) ?? -1) ?? ''),
        'inlineStr' => _texts(body),
        _ => v == null ? '' : _unescape(v),
      };
      while (cells.length < col) {
        cells.add('');
      }
      if (cells.length == col) {
        cells.add(value);
      } else {
        cells[col] = value;
      }
    }
    while (rows.length < rowNumber - 1) {
      rows.add(const []);
    }
    rows.add(cells);
  }
  return rows;
}

/// Data a partir do número de série do Excel (ex.: 46389 → 02/01/2027).
DateTime excelDate(num serial) => DateTime(1899, 12, 30).add(Duration(days: serial.floor()));

final _row = RegExp(r'<row\b([^>]*)>(.*?)</row>', dotAll: true);
final _cell = RegExp(r'<c\b([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true);
final _v = RegExp(r'<v>(.*?)</v>', dotAll: true);
final _t = RegExp(r'<t\b[^>]*>(.*?)</t>', dotAll: true);
final _si = RegExp(r'<si>(.*?)</si>', dotAll: true);

String? _attr(String attrs, String name) => RegExp('\\b$name="([^"]*)"').firstMatch(attrs)?.group(1);

int _column(String ref) {
  var n = 0;
  for (final ch in ref.codeUnits) {
    if (ch < 65 || ch > 90) break;
    n = n * 26 + (ch - 64);
  }
  return n - 1;
}

String _texts(String xml) => _t.allMatches(xml).map((m) => _unescape(m.group(1)!)).join();

List<String> _sharedStrings(String? xml) => xml == null ? const [] : [for (final m in _si.allMatches(xml)) _texts(m.group(1)!)];

/// Caminho da primeira aba, seguindo workbook.xml → workbook.xml.rels.
String? _firstSheet(String? Function(String) text) {
  final wb = text('xl/workbook.xml');
  final rels = text('xl/_rels/workbook.xml.rels');
  if (wb == null || rels == null) return null;
  final sheet = RegExp(r'<sheet\b([^>]*)/?>').firstMatch(wb);
  final id = sheet == null ? null : _attr(sheet.group(1)!, 'r:id');
  if (id == null) return null;
  for (final m in RegExp(r'<Relationship\b([^>]*)/?>').allMatches(rels)) {
    if (_attr(m.group(1)!, 'Id') != id) continue;
    final target = _attr(m.group(1)!, 'Target');
    if (target == null) return null;
    return target.startsWith('/') ? target.substring(1) : 'xl/$target';
  }
  return null;
}

String _unescape(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16)))
    .replaceAll('&amp;', '&');
