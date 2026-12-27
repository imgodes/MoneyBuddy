import 'package:intl/intl.dart';

final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
final _compact = NumberFormat.compactCurrency(locale: 'pt_BR', symbol: 'R\$');
final _percent = NumberFormat.decimalPercentPattern(locale: 'pt_BR', decimalDigits: 2);
final _date = DateFormat('dd/MM/yyyy', 'pt_BR');

/// Porcentagem com uma casa, para frases ("12,6%").
String pct1(double ratio) => '${NumberFormat('0.#', 'pt_BR').format(ratio * 100)}%';

String brl(num v) => _currency.format(v);
String brlCompact(num v) => _compact.format(v);
String pct(num ratio) => _percent.format(ratio);
String dateBr(DateTime d) => _date.format(d);

/// Dia e mês abreviado: "8 dez".
String dayMonth(DateTime d) => '${d.day} ${DateFormat('MMM', 'pt_BR').format(d).replaceAll('.', '')}';

/// Data por extenso, para frases: "10 de abril de 2027".
String dateLong(DateTime d) => DateFormat("d 'de' MMMM 'de' yyyy", 'pt_BR').format(d);

/// Converte "1.234,56", "1234.56" ou "1234,56" em double.
double? parseMoney(String input) {
  var s = input.trim().replaceAll('R\$', '').replaceAll(' ', '');
  if (s.isEmpty) return null;
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  }
  return double.tryParse(s);
}

String moneyInput(double v) => v == 0 ? '' : v.toStringAsFixed(2).replaceAll('.', ',');

/// Fração em texto para campo de porcentagem, sem zeros à toa: 0.115 → "11,5".
String percentInput(double ratio) {
  final s = (ratio * 100).toStringAsFixed(4).replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  return s.replaceAll('.', ',');
}

/// Primeira letra maiúscula, para começar uma frase.
String sentence(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
