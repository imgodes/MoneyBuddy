import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:intl/intl.dart';

import '../models/models.dart';
import 'app_state.dart';

const _type = XTypeGroup(label: 'Backup do MoneyBuddy', extensions: ['json'], uniformTypeIdentifiers: ['public.json']);

/// Um backup lido e conferido, ainda sem mexer nos dados do app.
class Backup {
  final String raw;
  final AppData data;
  const Backup._(this.raw, this.data);

  /// Quando foi feito (backups muito antigos não guardam a data).
  DateTime? get date => data.settings.lastBackup;

  /// Lê o texto de um backup. Lança [FormatException] com uma mensagem para mostrar à pessoa se não for um.
  static Backup parse(String raw) {
    if (raw.trim().isEmpty) throw const FormatException('Está vazio. Escolha o arquivo ou cole o texto do backup.');
    final Object? json;
    try {
      json = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Este texto não é um backup do MoneyBuddy, ou está incompleto.');
    }
    // Um JSON qualquer viraria um app vazio: exige as listas que todo backup tem.
    if (json is! Map<String, dynamic> || json['categories'] is! List || json['expenses'] is! List) {
      throw const FormatException('Este arquivo não é um backup do MoneyBuddy.');
    }
    final version = json['version'];
    if (version is int && version > AppData.schemaVersion) {
      throw const FormatException('Este backup é de uma versão mais nova do MoneyBuddy. Atualize o app e tente de novo.');
    }
    try {
      return Backup._(raw, AppData.fromJson(json));
    } catch (_) {
      throw const FormatException('O backup está danificado e não pôde ser lido.');
    }
  }

  /// "120 gastos", "2 receitas"... só o que tem.
  List<String> get contents => contentsOf(data);

  static List<String> contentsOf(AppData d) => [
    for (final (n, one, many) in [
      (d.expenses.length, 'gasto', 'gastos'),
      (d.incomes.length, 'receita', 'receitas'),
      (d.cards.length, 'cartão', 'cartões'),
      (d.debts.length, 'dívida', 'dívidas'),
      (d.investments.length, 'investimento', 'investimentos'),
      (d.plans.length, 'plano de compra', 'planos de compra'),
      (d.categories.length, 'categoria', 'categorias'),
    ])
      if (n > 0) '$n ${n == 1 ? one : many}',
  ];
}

/// Há algo da pessoa no app (além das categorias que já vêm prontas).
bool hasOwnData(AppData d) =>
    d.expenses.isNotEmpty ||
    d.incomes.isNotEmpty ||
    d.debts.isNotEmpty ||
    d.investments.isNotEmpty ||
    d.plans.isNotEmpty ||
    d.cards.isNotEmpty ||
    d.openingBalances.isNotEmpty;

/// Abre o seletor do sistema e grava o backup. Devolve o caminho, ou null se a pessoa cancelou.
Future<String?> saveBackupFile(AppState s, {String prefix = 'moneybuddy-backup'}) async {
  final now = DateTime.now();
  final place = await getSaveLocation(
    acceptedTypeGroups: const [_type],
    suggestedName: '$prefix-${DateFormat('yyyy-MM-dd').format(now)}.json',
    confirmButtonText: 'Salvar',
  );
  if (place == null) return null;
  File(place.path).writeAsStringSync(s.exportJson(at: now), flush: true);
  s.updateSettings(lastBackup: now);
  return place.path;
}

/// Abre o seletor do sistema e lê o arquivo escolhido. Null se a pessoa cancelou.
Future<Backup?> openBackupFile() async {
  final file = await openFile(acceptedTypeGroups: const [_type], confirmButtonText: 'Abrir');
  if (file == null) return null;
  final String raw;
  try {
    raw = File(file.path).readAsStringSync();
  } on FileSystemException {
    throw const FormatException('Não foi possível ler este arquivo como texto.');
  }
  return Backup.parse(raw);
}
