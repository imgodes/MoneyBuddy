import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;

/// Se o app instalado consegue se atualizar sozinho (e, se não, por quê).
class SelfUpdateSupport {
  final bool supported;
  final String? reason;
  const SelfUpdateSupport.yes()
      : supported = true,
        reason = null;
  const SelfUpdateSupport.no(this.reason) : supported = false;
}

/// Lê um SHA256SUMS.txt (formato do `sha256sum`): "hash  arquivo" ou "hash *arquivo".
Map<String, String> parseChecksums(String text) {
  final out = <String, String>{};
  for (final line in text.split('\n')) {
    final m = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$').firstMatch(line.trim());
    if (m != null) out[m.group(2)!] = m.group(1)!.toLowerCase();
  }
  return out;
}

Future<String> sha256OfFile(File f) async => (await sha256.bind(f.openRead()).first).toString();

/// Pasta MoneyBuddy.app que contém o executável em execução (macOS).
String? macAppBundle([String? executable]) {
  final exe = executable ?? Platform.resolvedExecutable;
  final i = exe.indexOf('.app/Contents/MacOS/');
  return i < 0 ? null : exe.substring(0, i + 4);
}

const linuxInstallDir = '/opt/moneybuddy';

SelfUpdateSupport selfUpdateSupport(String os) {
  if (!kReleaseMode) return const SelfUpdateSupport.no('Disponível apenas na versão instalada.');
  switch (os) {
    case 'macos':
      final app = macAppBundle();
      if (app == null) return const SelfUpdateSupport.no('Local do app não identificado.');
      if (app.startsWith('/Volumes/') || app.contains('/AppTranslocation/')) {
        return const SelfUpdateSupport.no('Arraste o MoneyBuddy para a pasta Aplicativos para atualizar automaticamente.');
      }
      final parent = File(app).parent;
      if (!_isWritable(parent.path)) {
        return SelfUpdateSupport.no('Sem permissão para alterar ${parent.path}.');
      }
      return const SelfUpdateSupport.yes();
    case 'windows':
      final dir = File(Platform.resolvedExecutable).parent;
      if (!File('${dir.path}\\unins000.exe').existsSync()) {
        return const SelfUpdateSupport.no('O app não foi instalado pelo instalador.');
      }
      return const SelfUpdateSupport.yes();
    case 'linux':
      if (!Platform.resolvedExecutable.startsWith('$linuxInstallDir/')) {
        return const SelfUpdateSupport.no('O app não foi instalado pelo pacote .deb.');
      }
      if (!File('/usr/bin/pkexec').existsSync() && !File('/bin/pkexec').existsSync()) {
        return const SelfUpdateSupport.no('pkexec não encontrado para instalar o pacote.');
      }
      return const SelfUpdateSupport.yes();
    default:
      return const SelfUpdateSupport.no('Sistema não suportado.');
  }
}

bool _isWritable(String dir) {
  try {
    final probe = File('$dir/.moneybuddy-write-test-$pid');
    probe.writeAsStringSync('');
    probe.deleteSync();
    return true;
  } catch (_) {
    return false;
  }
}

/// Instala o pacote baixado e reabre o app. Em caso de sucesso, o processo atual
/// é encerrado (não retorna); em caso de falha, lança uma exceção com a explicação.
Future<void> installAndRestart(String os, File installer) async {
  switch (os) {
    case 'windows':
      await _installWindows(installer);
    case 'linux':
      await _installLinux(installer);
    case 'macos':
      await _installMac(installer);
    default:
      throw UnsupportedError('Sistema não suportado');
  }
  exit(0);
}

// ---------------- Windows ----------------

Future<void> _installWindows(File setup) async {
  final exe = Platform.resolvedExecutable.toLowerCase();
  final programFiles = [
    Platform.environment['ProgramFiles'],
    Platform.environment['ProgramW6432'],
    Platform.environment['ProgramFiles(x86)'],
  ].whereType<String>().map((p) => p.toLowerCase());
  final allUsers = programFiles.any((p) => exe.startsWith('$p\\'));
  // Inno Setup: instala sem janelas, fecha o app se ainda estiver aberto e,
  // com /autoupdate=1, reabre o MoneyBuddy ao terminar (ver installer.iss).
  await Process.start(
    setup.path,
    [
      '/VERYSILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
      allUsers ? '/ALLUSERS' : '/CURRENTUSER',
      '/autoupdate=1',
    ],
    mode: ProcessStartMode.detached,
  );
}

// ---------------- Linux ----------------

Future<void> _installLinux(File deb) async {
  final pkexec = File('/usr/bin/pkexec').existsSync() ? '/usr/bin/pkexec' : '/bin/pkexec';
  final r = await Process.run(pkexec, ['dpkg', '-i', deb.path]);
  if (r.exitCode == 126 || r.exitCode == 127) {
    throw Exception('A instalação foi cancelada (senha não confirmada).');
  }
  if (r.exitCode != 0) {
    throw Exception('dpkg falhou (código ${r.exitCode}): ${'${r.stderr}'.trim()}');
  }
  await Process.start('$linuxInstallDir/moneybuddy', const [], mode: ProcessStartMode.detached);
}

// ---------------- macOS ----------------

/// Script que espera o app fechar, troca o .app pelo novo e reabre.
const macSwapScript = r'''#!/bin/sh
# Uso: swap.sh <pid> <app atual> <app novo>
PID="$1"; APP="$2"; NEW="$3"
i=0
while kill -0 "$PID" 2>/dev/null; do
  sleep 0.2
  i=$((i+1))
  [ "$i" -gt 300 ] && exit 1
done
OLD="$APP.old-$$"
if mv "$APP" "$OLD"; then
  if mv "$NEW" "$APP"; then
    rm -rf "$OLD"
  else
    mv "$OLD" "$APP"
  fi
fi
xattr -dr com.apple.quarantine "$APP" 2>/dev/null
open "$APP"
''';

/// Copia o app de dentro do .dmg para ao lado do app atual. Retorna o caminho copiado.
Future<String> macStageFromDmg(File dmg, String currentApp) async {
  final mount = await Directory.systemTemp.createTemp('moneybuddy-dmg');
  final attach = await Process.run('/usr/bin/hdiutil', [
    'attach', '-nobrowse', '-noautoopen', '-readonly', '-mountpoint', mount.path, dmg.path, //
  ]);
  if (attach.exitCode != 0) throw Exception('Não foi possível abrir o .dmg: ${'${attach.stderr}'.trim()}');
  try {
    final apps = mount.listSync().whereType<Directory>().where((d) => d.path.endsWith('.app')).toList();
    if (apps.isEmpty) throw Exception('O .dmg não contém o app.');
    final src = apps.first.path;

    final newId = await _bundleId(src);
    final curId = await _bundleId(currentApp);
    if (newId == null || newId != curId) throw Exception('O app baixado não é o MoneyBuddy ($newId).');

    final staged = '${File(currentApp).parent.path}/.MoneyBuddy-update.app';
    if (Directory(staged).existsSync()) Directory(staged).deleteSync(recursive: true);
    final copy = await Process.run('/usr/bin/ditto', [src, staged]);
    if (copy.exitCode != 0) throw Exception('Falha ao copiar o app: ${'${copy.stderr}'.trim()}');
    return staged;
  } finally {
    await Process.run('/usr/bin/hdiutil', ['detach', mount.path, '-force']);
    try {
      mount.deleteSync();
    } catch (_) {}
  }
}

Future<String?> _bundleId(String app) async {
  final r = await Process.run('/usr/bin/plutil', ['-extract', 'CFBundleIdentifier', 'raw', '$app/Contents/Info.plist']);
  return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
}

/// Inicia (desacoplado) o script que troca [currentApp] por [staged] assim que [waitPid] terminar.
Future<void> macStartSwap(String currentApp, String staged, int waitPid) async {
  final dir = await Directory.systemTemp.createTemp('moneybuddy-swap');
  final script = File('${dir.path}/swap.sh')..writeAsStringSync(macSwapScript);
  await Process.start('/bin/sh', [script.path, '$waitPid', currentApp, staged], mode: ProcessStartMode.detached);
}

Future<void> _installMac(File dmg) async {
  final app = macAppBundle();
  if (app == null) throw Exception('Local do app não identificado.');
  final staged = await macStageFromDmg(dmg, app);
  await macStartSwap(app, staged, pid);
}
