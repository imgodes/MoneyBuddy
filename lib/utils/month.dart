import 'package:intl/intl.dart';

/// Representa um mês de competência (ano/mês), sem dia.
/// Internamente é um índice inteiro: ano * 12 + (mês - 1),
/// o que torna somas/subtrações de meses triviais.
class YearMonth implements Comparable<YearMonth> {
  final int index;

  const YearMonth._(this.index);

  factory YearMonth(int year, int month) => YearMonth._(year * 12 + (month - 1));

  factory YearMonth.fromDate(DateTime d) => YearMonth(d.year, d.month);

  factory YearMonth.now() => YearMonth.fromDate(DateTime.now());

  /// Formato "2026-12".
  factory YearMonth.parse(String key) {
    final parts = key.split('-');
    return YearMonth(int.parse(parts[0]), int.parse(parts[1]));
  }

  int get year => index ~/ 12;
  int get month => index % 12 + 1;

  YearMonth add(int months) => YearMonth._(index + months);

  /// Quantidade de meses de [other] até este (this - other).
  int diff(YearMonth other) => index - other.index;

  DateTime get firstDay => DateTime(year, month, 1);

  int get daysInMonth => DateTime(year, month + 1, 0).day;

  /// Cria uma data neste mês limitando o dia ao último dia do mês.
  DateTime dateWithDay(int day) => DateTime(year, month, day.clamp(1, daysInMonth));

  String get key => '$year-${month.toString().padLeft(2, '0')}';

  /// Para títulos e para o começo de uma frase: "Dezembro de 2026".
  String get label => name[0].toUpperCase() + name.substring(1);

  /// Para o meio de uma frase: "dezembro de 2026".
  String get name => DateFormat("MMMM 'de' yyyy", 'pt_BR').format(firstDay);

  /// Para tabelas, etiquetas, eixos e linhas do tempo: "dez/26".
  String get shortLabel => DateFormat('MMM/yy', 'pt_BR').format(firstDay).replaceAll('.', '');

  bool operator <(YearMonth o) => index < o.index;
  bool operator <=(YearMonth o) => index <= o.index;
  bool operator >(YearMonth o) => index > o.index;
  bool operator >=(YearMonth o) => index >= o.index;

  @override
  bool operator ==(Object other) => other is YearMonth && other.index == index;

  @override
  int get hashCode => index.hashCode;

  @override
  int compareTo(YearMonth other) => index.compareTo(other.index);

  @override
  String toString() => key;
}
