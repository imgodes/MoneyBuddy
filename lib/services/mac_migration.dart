import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Até a versão 1.1 o app do macOS rodava na sandbox da Apple, que guarda as
/// preferências (onde ficam os dados) em `~/Library/Containers/<bundle>/`.
/// Sem a sandbox (necessário para o app se atualizar sozinho), elas passam a ficar
/// em ~/Library/Preferences. Esta rotina copia os dados antigos uma única vez.
/// A cópia antiga nunca é apagada.
enum MigrationResult { notNeeded, migrated, failed }

const _doneKey = 'mac_sandbox_migration_done';

Future<MigrationResult> migrateMacSandboxData() async {
  if (!Platform.isMacOS) return MigrationResult.notNeeded;
  final prefs = await SharedPreferences.getInstance();
  if (prefs.getBool(_doneKey) == true) return MigrationResult.notNeeded;

  final home = Platform.environment['HOME'] ?? '';
  // Ainda dentro da sandbox (HOME aponta para o container): nada a fazer.
  if (home.isEmpty || home.contains('/Library/Containers/')) return MigrationResult.notNeeded;

  try {
    final bundleId = (await PackageInfo.fromPlatform()).packageName;
    final file = File('$home/Library/Containers/$bundleId/Data/Library/Preferences/$bundleId.plist');
    if (!file.existsSync()) {
      await prefs.setBool(_doneKey, true);
      return MigrationResult.notNeeded;
    }
    final r = await Process.run('/usr/bin/plutil', ['-convert', 'json', '-o', '-', file.path]);
    if (r.exitCode != 0) throw Exception('plutil: ${'${r.stderr}'.trim()}');
    final copied = await applyLegacyPrefs(prefs, jsonDecode('${r.stdout}') as Map<String, dynamic>);
    await prefs.setBool(_doneKey, true);
    debugPrint('Migração da sandbox: $copied chave(s) copiadas.');
    return copied > 0 ? MigrationResult.migrated : MigrationResult.notNeeded;
  } catch (e) {
    debugPrint('Falha na migração da sandbox: $e');
    return MigrationResult.failed;
  }
}

/// Copia as chaves "flutter.*" do plist antigo para as preferências atuais.
/// Os dados antigos têm prioridade: nesta etapa as preferências novas estão vazias
/// (ou só têm o que foi criado numa tentativa anterior que falhou).
@visibleForTesting
Future<int> applyLegacyPrefs(SharedPreferences prefs, Map<String, dynamic> legacy) async {
  var n = 0;
  for (final MapEntry(:key, :value) in legacy.entries) {
    if (!key.startsWith('flutter.')) continue;
    final k = key.substring('flutter.'.length);
    if (k == _doneKey) continue;
    switch (value) {
      case String v:
        await prefs.setString(k, v);
      case bool v:
        await prefs.setBool(k, v);
      case int v:
        await prefs.setInt(k, v);
      case double v:
        await prefs.setDouble(k, v);
      case List v when v.every((e) => e is String):
        await prefs.setStringList(k, v.cast<String>());
      default:
        continue;
    }
    n++;
  }
  return n;
}
