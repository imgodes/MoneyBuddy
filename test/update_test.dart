import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:money_buddy/services/mac_migration.dart';
import 'package:money_buddy/services/self_updater.dart';
import 'package:money_buddy/services/update_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('compara versões', () {
    expect(compareVersions('1.0.1', '1.0.0'), greaterThan(0));
    expect(compareVersions('v1.2.0', '1.10.0'), lessThan(0));
    expect(compareVersions('2.0.0+5', '2.0.0'), 0);
    expect(compareVersions('1.0', '1.0.0'), 0);
  });

  test('escolhe instalador por sistema', () {
    final r = ReleaseInfo.fromJson({
      'tag_name': 'v1.2.0',
      'html_url': 'https://example.com',
      'body': '',
      'assets': [
        {'name': 'MoneyBuddy-1.2.0-macos.dmg', 'browser_download_url': 'mac'},
        {'name': 'MoneyBuddy-1.2.0-windows-setup.exe', 'browser_download_url': 'win'},
        {'name': 'moneybuddy_1.2.0_amd64.deb', 'browser_download_url': 'deb'},
      ],
    });
    expect(r.version, '1.2.0');
    expect(r.assetFor('macos')!.url, 'mac');
    expect(r.assetFor('windows')!.url, 'win');
    expect(r.assetFor('linux')!.url, 'deb');
  });

  test('lê SHA256SUMS.txt', () {
    final a = 'a' * 64, b = 'B' * 64;
    final m = parseChecksums('$a  MoneyBuddy-1.2.0-macos.dmg\n$b *moneybuddy_1.2.0_amd64.deb\nlixo\n');
    expect(m['MoneyBuddy-1.2.0-macos.dmg'], a);
    expect(m['moneybuddy_1.2.0_amd64.deb'], 'b' * 64);
    expect(m.length, 2);
  });

  test('acha o .app do executável', () {
    expect(macAppBundle('/Applications/MoneyBuddy.app/Contents/MacOS/MoneyBuddy'), '/Applications/MoneyBuddy.app');
    expect(macAppBundle('/opt/moneybuddy/moneybuddy'), isNull);
  });

  group('atualização automática', () {
    final payload = utf8.encode('instalador de mentira');
    ReleaseInfo release({bool withSums = true}) => ReleaseInfo.fromJson({
          'tag_name': 'v9.0.0',
          'html_url': 'https://example.com',
          'body': '',
          'assets': [
            {'name': 'MoneyBuddy-9.0.0-macos.dmg', 'browser_download_url': 'https://dl/mac.dmg'},
            {'name': 'MoneyBuddy-9.0.0-windows-setup.exe', 'browser_download_url': 'https://dl/win.exe'},
            {'name': 'moneybuddy_9.0.0_amd64.deb', 'browser_download_url': 'https://dl/linux.deb'},
            if (withSums) {'name': 'SHA256SUMS.txt', 'browser_download_url': 'https://dl/sums'},
          ],
        });

    UpdateService service(String sumsBody) {
      final u = UpdateService(
        client: MockClient((req) async {
          if (req.url.path == '/sums') return http.Response(sumsBody, 200);
          return http.Response.bytes(payload, 200);
        }),
      );
      u.latest = release();
      u.status = UpdateStatus.available;
      return u;
    }

    test('recusa arquivo que não confere com o checksum', () async {
      final u = service(['MoneyBuddy-9.0.0-macos.dmg', 'MoneyBuddy-9.0.0-windows-setup.exe', 'moneybuddy_9.0.0_amd64.deb']
          .map((n) => '${'0' * 64}  $n')
          .join('\n'));
      var restarted = false;
      await u.installUpdate(beforeRestart: () async => restarted = true);
      expect(u.phase, InstallPhase.failed);
      expect(u.installError, contains('não confere'));
      expect(restarted, isFalse);
      expect(u.showBanner, isTrue);
    });

    test('falha se a release não tem o checksum do instalador', () async {
      final u = service('${sha256.convert(payload)}  outro-arquivo.zip');
      await u.installUpdate();
      expect(u.phase, InstallPhase.failed);
      expect(u.installError, contains('não encontrado'));
    });

    test('sem SHA256SUMS.txt não oferece atualização automática', () {
      final u = UpdateService()..latest = release(withSums: false);
      expect(u.canSelfUpdate, isFalse);
    });
  });

  test('copia preferências da sandbox antiga', () async {
    SharedPreferences.setMockInitialValues({'money_buddy_data_v1': '{"seed":true}'});
    final prefs = await SharedPreferences.getInstance();
    final n = await applyLegacyPrefs(prefs, {
      'flutter.money_buddy_data_v1': '{"real":true}',
      'flutter.update_auto_check': false,
      'flutter.algum_int': 3,
      'flutter.lista': ['a', 'b'],
      'NSWindow Frame main': '0 0 100 100',
    });
    expect(n, 4);
    expect(prefs.getString('money_buddy_data_v1'), '{"real":true}');
    expect(prefs.getBool('update_auto_check'), isFalse);
    expect(prefs.getInt('algum_int'), 3);
    expect(prefs.getStringList('lista'), ['a', 'b']);
  });
}
