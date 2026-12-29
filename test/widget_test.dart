import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sing_box/sing_box.dart';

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

  test('AppUpdateInfo parses 1.5.0 universal manifest', () {
    final info = AppUpdateInfo.fromJson({
      'versionCode': 6003,
      'versionName': '1.5.0',
      'changelog': 'تغییرات',
      'apkUrl':
          'https://github.com/farojen212-collab/sv-vpn/releases/download/v1.5.0/SV-VPN-1.5.0-universal.apk',
      'apkSha256': 'dd',
    });
    expect(info.versionCode, 6003);
    expect(info.versionName, '1.5.0');
    expect(
      info.urlForAbi('arm64-v8a'),
      'https://github.com/farojen212-collab/sv-vpn/releases/download/v1.5.0/SV-VPN-1.5.0-universal.apk',
    );
    expect(info.urlForAbi('x86_64'), info.urlForAbi('armeabi-v7a'));
    expect(info.shaForAbi('arm64-v8a'), 'dd');
  });

  test('1.5.0 free sources include Outline, Mahsa NG and extra MLM sources', () {
    final ids = FreeConfigsService.sources.map((s) => s.id).toSet();
    for (final id in [
      'shadowmere',
      'shadowmere-seed',
      'mahsa-mci-1',
      'mahsa-mtn-4',
      'openray-ss',
      'v2rayroot-vless',
      'multi-proxy-tested',
      'kingo-vpn',
    ]) {
      expect(ids, contains(id));
    }
    final assetSource = FreeConfigsService.sources.firstWhere(
      (s) => s.id == 'shadowmere-seed',
    );
    expect(assetSource.asset, FreeConfigsService.shadowmereSeedAsset);
    expect(assetSource.urls, isEmpty);
  });

  test('1.6.0 free sources include the bundled Amnezia WireGuard seed', () {
    final ids = FreeConfigsService.sources.map((s) => s.id).toSet();
    expect(ids, contains('amnezia-seed'));
    final source = FreeConfigsService.sources.firstWhere(
      (s) => s.id == 'amnezia-seed',
    );
    expect(source.asset, FreeConfigsService.amneziaSeedAsset);
    expect(source.shortTitle, 'Amnezia');
    expect(source.urls, isEmpty);
    expect(source.optional, isTrue);
  });

  test('bundled Amnezia seed contains parseable WireGuard configs', () async {
    final file = File(FreeConfigsService.amneziaSeedAsset);
    expect(file.existsSync(), isTrue);
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    expect(json['v'], 1);
    final servers = (json['servers'] as List<dynamic>).cast<Map<String, dynamic>>();
    expect(servers, hasLength(135));
    var parsed = 0;
    for (final entry in servers) {
      final conf = entry['r'];
      expect(conf, isA<String>());
      final outbound = SingBoxShareLink.parseWireGuardConfig(
        conf as String,
        core: SingBoxCore.lx,
      );
      expect(outbound.type, 'wireguard');
      expect(outbound.isEndpoint, isTrue);
      expect(outbound.server, isNotNull);
      expect(outbound.serverPort, greaterThan(0));
      parsed++;
    }
    expect(parsed, 135);
  });

  test('bundled Shadowmere seed contains valid Outline ss:// keys', () async {
    final file = File(FreeConfigsService.shadowmereSeedAsset);
    expect(file.existsSync(), isTrue);
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final results = json['results'] as List<dynamic>;
    expect(results, hasLength(186));
    expect(
      results.every(
        (e) => ((e as Map<String, dynamic>)['url'] as String).startsWith('ss://'),
      ),
      isTrue,
    );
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
