import 'package:flutter_test/flutter_test.dart';
import 'package:money_buddy/services/update_service.dart';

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
}
