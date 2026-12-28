import 'package:flutter_test/flutter_test.dart';

import 'package:takvpn/services/free_configs_service.dart';
import 'package:takvpn/services/update_service.dart';
import 'package:takvpn/utils/format.dart';

void main() {
  test('formatBytes formats units', () {
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1024), '1.0 KB');
    expect(formatBytes(1024 * 1024), '1.0 MB');
  });

  test('formatDuration formats clock', () {
    expect(formatDuration(const Duration(seconds: 65)), '01:05');
    expect(formatDuration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
  });

  test('protocolLabel maps protocols', () {
    expect(protocolLabel('vless'), 'VLESS');
    expect(protocolLabel('shadowsocks'), 'Shadowsocks');
    expect(protocolLabel('hysteria2'), 'Hysteria2');
  });

  test('AppUpdateInfo parses manifest and picks the device ABI', () {
    final info = AppUpdateInfo.fromJson({
      'versionCode': '4',
      'versionName': '1.3.0',
      'changelog': 'تست',
      'apkUrls': {
        'arm64-v8a': 'https://example.com/arm64.apk',
        'armeabi-v7a': 'https://example.com/armv7.apk',
      },
      'sha256': {
        'arm64-v8a': 'aa',
        'armeabi-v7a': 'bb',
      },
    });
    expect(info.versionCode, 4);
    expect(info.versionName, '1.3.0');
    expect(info.changelog, 'تست');
    expect(info.urlForAbi('arm64-v8a'), 'https://example.com/arm64.apk');
    expect(info.shaForAbi('armeabi-v7a'), 'bb');
    expect(info.urlForAbi('x86_64'), isNull);
  });

  test('AppUpdateInfo supports a single default APK', () {
    final info = AppUpdateInfo.fromJson({
      'versionCode': 5,
      'versionName': '1.4.0',
      'apkUrl': 'https://example.com/universal.apk',
      'apkSha256': 'cc',
    });
    expect(info.urlForAbi('arm64-v8a'), 'https://example.com/universal.apk');
    expect(info.shaForAbi('x86_64'), 'cc');
  });

  test('normalizeTelegramChannel accepts public usernames and links', () {
    expect(FreeConfigsService.normalizeTelegramChannel('@Farah_VPN'), 'Farah_VPN');
    expect(
      FreeConfigsService.normalizeTelegramChannel('https://t.me/ConfigsHUB?x=1'),
      'ConfigsHUB',
    );
    expect(
      FreeConfigsService.normalizeTelegramChannel('t.me/s/GalaxyMVPN/'),
      'GalaxyMVPN',
    );
    expect(FreeConfigsService.normalizeTelegramChannel('https://t.me/+invite'), isNull);
    expect(
      FreeConfigsService.normalizeTelegramChannel('https://t.me/joinchat/abc'),
      isNull,
    );
    expect(FreeConfigsService.normalizeTelegramChannel('bad name'), isNull);
  });

  test('parseSharedContent extracts configs and subscription URLs', () {
    const vless =
        'vless://11111111-2222-3333-4444-555555555555@example.com:443?encryption=none&security=tls&type=ws#Test';
    final content = FreeConfigsService.parseSharedContent(
      'پست کانال:\n$vless\nاشتراک: https://sub.example.com/link?token=abc&amp;x=1\nکانال: https://t.me/SomeChannel/12\nتکرار: $vless',
    );
    expect(content.configLinks, [vless]);
    expect(
      content.subscriptionUrls,
      ['https://sub.example.com/link?token=abc&x=1'],
    );
  });
}
