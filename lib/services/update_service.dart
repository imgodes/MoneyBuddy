import 'dart:convert';
import 'dart:io' show Directory, File, Platform;

import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'self_updater.dart';

const githubOwner = 'imgodes';
const githubRepo = 'MoneyBuddy';
const releasesPage = 'https://github.com/$githubOwner/$githubRepo/releases';

class ReleaseAsset {
  final String name;
  final String url;
  const ReleaseAsset(this.name, this.url);
}

class ReleaseInfo {
  final String version;
  final String tagName;
  final String htmlUrl;
  final String notes;
  final List<ReleaseAsset> assets;

  const ReleaseInfo({
    required this.version,
    required this.tagName,
    required this.htmlUrl,
    required this.notes,
    required this.assets,
  });

  factory ReleaseInfo.fromJson(Map<String, dynamic> j) {
    final tag = j['tag_name'] as String;
    return ReleaseInfo(
      version: tag.startsWith('v') ? tag.substring(1) : tag,
      tagName: tag,
      htmlUrl: j['html_url'] as String,
      notes: (j['body'] as String?) ?? '',
      assets: [
        for (final a in (j['assets'] as List? ?? []))
          ReleaseAsset(a['name'] as String, a['browser_download_url'] as String),
      ],
    );
  }

  /// Instalador adequado ao sistema atual.
  ReleaseAsset? assetFor(String os) {
    final exts = switch (os) {
      'macos' => ['.dmg'],
      'windows' => ['-setup.exe', '.exe'],
      'linux' => ['.deb', '.appimage'],
      _ => <String>[],
    };
    for (final ext in exts) {
      final a = assets.where((a) => a.name.toLowerCase().endsWith(ext)).firstOrNull;
      if (a != null) return a;
    }
    return null;
  }

  ReleaseAsset? get checksums => assets.where((a) => a.name == 'SHA256SUMS.txt').firstOrNull;
}

/// Compara versões "1.2.3" (ignora sufixo +build e pré-release). Retorna <0, 0 ou >0.
int compareVersions(String a, String b) {
  List<int> parse(String v) => v
      .split('+')
      .first
      .split('-')
      .first
      .replaceFirst(RegExp('^v'), '')
      .split('.')
      .map((p) => int.tryParse(p) ?? 0)
      .toList();
  final pa = parse(a), pb = parse(b);
  for (var i = 0; i < 3; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

enum UpdateStatus { idle, checking, upToDate, available, error }

/// Etapas da atualização automática (baixar → conferir → instalar e reabrir).
enum InstallPhase { none, downloading, verifying, installing, failed }

/// Consulta o GitHub Releases para saber se existe versão mais nova.
class UpdateService extends ChangeNotifier {
  static const _lastCheckKey = 'update_last_check';
  static const _autoKey = 'update_auto_check';
  static const _dismissedKey = 'update_dismissed_version';

  final http.Client _client;
  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  String currentVersion = '0.0.0';
  UpdateStatus status = UpdateStatus.idle;
  ReleaseInfo? latest;
  String? error;
  bool autoCheck = true;
  String? _dismissed;

  InstallPhase phase = InstallPhase.none;
  /// Progresso do download (0..1), ou null se o tamanho for desconhecido.
  double? progress;
  String? installError;

  SelfUpdateSupport? _support;
  SelfUpdateSupport get selfUpdate => _support ??= selfUpdateSupport(os);

  /// O app consegue baixar e instalar sozinho a versão disponível.
  bool get canSelfUpdate =>
      latest != null && latest!.assetFor(os) != null && latest!.checksums != null && selfUpdate.supported;

  bool get installing =>
      phase == InstallPhase.downloading || phase == InstallPhase.verifying || phase == InstallPhase.installing;

  /// Mostrar o aviso no app (atualização disponível e não dispensada).
  bool get showBanner =>
      installing ||
      phase == InstallPhase.failed ||
      (status == UpdateStatus.available && latest != null && latest!.version != _dismissed);

  String get os => kIsWeb
      ? 'web'
      : Platform.isMacOS
          ? 'macos'
          : Platform.isWindows
              ? 'windows'
              : Platform.isLinux
                  ? 'linux'
                  : 'other';

  Future<void> init() async {
    try {
      currentVersion = (await PackageInfo.fromPlatform()).version;
    } catch (e) {
      debugPrint('PackageInfo indisponível: $e');
    }
    final prefs = await SharedPreferences.getInstance();
    autoCheck = prefs.getBool(_autoKey) ?? true;
    _dismissed = prefs.getString(_dismissedKey);
    notifyListeners();

    final last = DateTime.tryParse(prefs.getString(_lastCheckKey) ?? '');
    if (autoCheck && (last == null || DateTime.now().difference(last) > const Duration(hours: 6))) {
      await check(silent: true);
    }
  }

  Future<void> setAutoCheck(bool v) async {
    autoCheck = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setBool(_autoKey, v);
  }

  Future<void> dismiss() async {
    _dismissed = latest?.version;
    notifyListeners();
    if (_dismissed != null) (await SharedPreferences.getInstance()).setString(_dismissedKey, _dismissed!);
  }

  Future<void> check({bool silent = false}) async {
    status = UpdateStatus.checking;
    error = null;
    notifyListeners();
    try {
      final res = await _client.get(
        Uri.parse('https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest'),
        headers: {'Accept': 'application/vnd.github+json', 'User-Agent': 'MoneyBuddy-app'},
      ).timeout(const Duration(seconds: 15));
      if (res.statusCode == 404) {
        latest = null;
        status = UpdateStatus.upToDate;
      } else if (res.statusCode != 200) {
        throw Exception('GitHub respondeu ${res.statusCode}');
      } else {
        latest = ReleaseInfo.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
        status = compareVersions(latest!.version, currentVersion) > 0 ? UpdateStatus.available : UpdateStatus.upToDate;
      }
      (await SharedPreferences.getInstance()).setString(_lastCheckKey, DateTime.now().toIso8601String());
    } catch (e) {
      error = '$e';
      status = silent ? UpdateStatus.idle : UpdateStatus.error;
    }
    notifyListeners();
  }

  /// Baixa o instalador, confere o SHA-256 com o SHA256SUMS.txt da release, instala e reabre o app.
  /// [beforeRestart] roda antes de o app fechar (ex.: gravar dados pendentes).
  Future<void> installUpdate({Future<void> Function()? beforeRestart}) async {
    final release = latest;
    final asset = release?.assetFor(os);
    final sums = release?.checksums;
    if (release == null || asset == null || sums == null || installing) return;
    installError = null;
    phase = InstallPhase.downloading;
    progress = 0;
    notifyListeners();
    try {
      final sumsRes = await _client.get(Uri.parse(sums.url)).timeout(const Duration(seconds: 30));
      if (sumsRes.statusCode != 200) throw Exception('Não foi possível baixar os checksums (${sumsRes.statusCode}).');
      final expected = parseChecksums(sumsRes.body)[asset.name];
      if (expected == null) throw Exception('Checksum de ${asset.name} não encontrado na release.');

      final dir = await Directory.systemTemp.createTemp('moneybuddy-update');
      final file = File('${dir.path}/${asset.name}');
      await _download(asset.url, file);

      phase = InstallPhase.verifying;
      progress = null;
      notifyListeners();
      final actual = await sha256OfFile(file);
      if (actual != expected) {
        await file.delete();
        throw Exception('O arquivo baixado não confere com o checksum da release. Tente novamente.');
      }

      phase = InstallPhase.installing;
      notifyListeners();
      if (beforeRestart != null) await beforeRestart();
      await installAndRestart(os, file);
    } catch (e) {
      installError = '$e'.replaceFirst('Exception: ', '');
      phase = InstallPhase.failed;
      progress = null;
      notifyListeners();
    }
  }

  Future<void> _download(String url, File file) async {
    final res = await _client.send(http.Request('GET', Uri.parse(url))..headers['User-Agent'] = 'MoneyBuddy-app');
    if (res.statusCode != 200) throw Exception('Download falhou (${res.statusCode}).');
    final total = res.contentLength;
    var received = 0;
    var lastNotified = -1.0;
    final sink = file.openWrite();
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 60))) {
        sink.add(chunk);
        received += chunk.length;
        if (total != null && total > 0) {
          progress = received / total;
          if (progress! - lastNotified >= 0.01) {
            lastNotified = progress!;
            notifyListeners();
          }
        }
      }
    } finally {
      await sink.close();
    }
  }

  /// Abre o download do instalador do sistema atual (ou a página da release).
  Future<void> openDownload() async {
    final url = latest?.assetFor(os)?.url ?? latest?.htmlUrl ?? releasesPage;
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  Future<void> openReleasePage() async {
    await launchUrl(Uri.parse(latest?.htmlUrl ?? releasesPage), mode: LaunchMode.externalApplication);
  }
}
