import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:takvpn/services/embedded_cores_service.dart';
import 'package:takvpn/services/engine_options_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WarpOptions', () {
    test('defaults only send the stable base options to native', () {
      const options = WarpOptions();
      expect(options.toNativeOptions(), {
        'protocol': 'masque',
        'scan': 'turbo',
        'ip': 'v4',
        'transport': 'auto',
      });
    });

    test('fromMap normalises enums, clamps numbers and trims strings', () {
      final options = WarpOptions.fromMap({
        'protocol': 'wg',
        'scan': 'stealth',
        'ip': 'bogus',
        'transport': 'h2',
        'ech': '  AAAA  ',
        'fragment': true,
        'fragmentSize': 999999,
        'fragmentDelay': -5,
        'noize': 'aggressive',
        'keepalive': -1,
        'staleSecs': 1,
        'validateSecs': 99999,
        'reconnectSecs': 42,
        'quickReconnect': false,
        'exitLoc': '  !IR,DE  ',
        'exitLocSecs': 1,
        'peer': ' 1.2.3.4:443 ',
        'wgPeer': ' 5.6.7.8:2408 ',
        'nat64': ' 64:ff9b::/96 ',
      });
      expect(options.protocol, 'wg');
      expect(options.scan, 'verified');
      expect(options.ip, 'v4');
      expect(options.transport, 'h2');
      expect(options.ech, 'AAAA');
      expect(options.fragment, isTrue);
      expect(options.fragmentSize, 65535);
      expect(options.fragmentDelay, 0);
      expect(options.noize, 'aggressive');
      expect(options.keepalive, 0);
      expect(options.staleSecs, 10);
      expect(options.validateSecs, 3600);
      expect(options.reconnectSecs, 42);
      expect(options.quickReconnect, isFalse);
      expect(options.exitLoc, '!IR,DE');
      expect(options.exitLocSecs, 5);
      expect(options.peer, '1.2.3.4:443');
      expect(options.wgPeer, '5.6.7.8:2408');
      expect(options.nat64, '64:ff9b::/96');
    });

    test('fromMap falls back to safe defaults for unknown values', () {
      final options = WarpOptions.fromMap({
        'protocol': 'openvpn',
        'scan': 'warp',
        'ip': 4,
        'transport': null,
        'noize': 'turbo',
        'quickReconnect': 'no',
        'peer': 123,
      });
      expect(options, const WarpOptions());
      expect(options.quickReconnect, isTrue);
      expect(options.noize, '');
    });

    test('toNativeOptions only includes protocol-relevant extras', () {
      const masque = WarpOptions(
        protocol: 'masque',
        noize: 'aggressive',
        validateSecs: 30,
        reconnectSecs: 10,
        nat64: '64:ff9b::/96',
        keepalive: 9,
        staleSecs: 90,
        exitLoc: 'DE',
        fragment: true,
        fragmentSize: 100,
        fragmentDelay: 2,
        ech: 'AAAA',
      );
      final map = masque.toNativeOptions();
      expect(map['noize'], isNull);
      expect(map['nat64'], isNull);
      expect(map['keepalive'], isNull);
      expect(map['staleSecs'], isNull);
      expect(map['validateSecs'], 30);
      expect(map['reconnectSecs'], 10);
      expect(map['exitLoc'], 'DE');
      expect(map['exitLocSecs'], 60);
      expect(map['fragment'], isTrue);
      expect(map['fragmentSize'], 100);
      expect(map['fragmentDelay'], 2);
      expect(map['ech'], 'AAAA');

      const gool = WarpOptions(
        protocol: 'gool',
        noize: 'off',
        keepalive: 9,
        staleSecs: 90,
        nat64: '64:ff9b::/96',
        validateSecs: 30,
        reconnectSecs: 10,
        quickReconnect: false,
      );
      final goolMap = gool.toNativeOptions();
      expect(goolMap['noize'], 'off');
      expect(goolMap['keepalive'], 9);
      expect(goolMap['staleSecs'], 90);
      expect(goolMap['nat64'], '64:ff9b::/96');
      expect(goolMap['validateSecs'], isNull);
      expect(goolMap['reconnectSecs'], isNull);
      expect(goolMap['quickReconnect'], isFalse);

      const wg = WarpOptions(protocol: 'wg', fragment: false, fragmentSize: 100);
      final wgMap = wg.toNativeOptions();
      expect(wgMap.containsKey('fragment'), isFalse);
      expect(wgMap.containsKey('fragmentSize'), isFalse);
      expect(wgMap.containsKey('noize'), isFalse);
    });

    test('map round-trip preserves values', () {
      const original = WarpOptions(
        protocol: 'gool',
        scan: 'ironclad',
        ip: 'v6',
        transport: 'h3',
        ech: 'AQID',
        fragment: true,
        fragmentSize: 64,
        fragmentDelay: 3,
        noize: 'light',
        keepalive: 25,
        staleSecs: 300,
        validateSecs: 15,
        reconnectSecs: 20,
        quickReconnect: false,
        exitLoc: 'SE',
        exitLocSecs: 90,
        peer: '1.1.1.1:443',
        wgPeer: '2.2.2.2:2408',
        nat64: '64:ff9b::/96',
      );
      expect(WarpOptions.fromMap(original.toMap()), original);
    });
  });

  group('TorOptions', () {
    test('parseBridgeLines strips Bridge prefix, comments and separators', () {
      expect(
        TorOptions.parseBridgeLines(
          'Bridge obfs4 1.2.3.4:443 ABC cert=xyz\r\n'
          '# a comment\n'
          '\n'
          '  ;snowflake 192.0.2.3:80 fingerprint=abc  \n'
          'bridge webtunnel 5.6.7.8:443 DEF\n',
        ),
        [
          'obfs4 1.2.3.4:443 ABC cert=xyz',
          'snowflake 192.0.2.3:80 fingerprint=abc',
          'webtunnel 5.6.7.8:443 DEF',
        ],
      );
      expect(TorOptions.parseBridgeLines('   \n#only comment\n'), isEmpty);
    });

    test('fromMap normalises country, mode and clamps timers', () {
      final options = TorOptions.fromMap({
        'country': ' DE! ',
        'bridgeMode': 'manual',
        'bridgeLines': 'Bridge obfs4 x',
        'directSecs': 1,
        'stallSecs': 9999,
        'bridgeSecs': 10,
      });
      expect(options.country, 'de');
      expect(options.bridgeMode, 'manual');
      expect(options.directSecs, 15);
      expect(options.stallSecs, 240);
      expect(options.bridgeSecs, 45);

      expect(TorOptions.fromMap({'country': 'Germany'}).country, 'ir');
      expect(TorOptions.fromMap({'country': 'USA'}).country, 'ir');
      expect(TorOptions.fromMap({'bridgeMode': 'weird'}).bridgeMode, 'auto');
      expect(TorOptions.fromMap({'country': 'US'}).country, 'us');
    });

    test('toNativeOptions maps modes and falls back when manual is empty', () {
      const auto = TorOptions();
      expect(auto.toNativeOptions(), {
        'torCountry': 'ir',
        'torBridgeMode': 'auto',
        'torDirectSecs': 45,
        'torStallSecs': 75,
        'torBridgeSecs': 180,
      });

      const off = TorOptions(country: 'de', bridgeMode: 'off');
      final offMap = off.toNativeOptions();
      expect(offMap['torBridgeMode'], 'off');
      expect(offMap.containsKey('torBridges'), isFalse);

      const manual = TorOptions(
        country: 'nl',
        bridgeMode: 'manual',
        bridgeLines: 'Bridge obfs4 1.2.3.4:443 A\r\n# ignored\nsnowflake x',
      );
      final manualMap = manual.toNativeOptions();
      expect(manualMap['torBridgeMode'], 'manual');
      expect(manualMap['torBridges'], 'obfs4 1.2.3.4:443 A;snowflake x');

      const emptyManual = TorOptions(
        bridgeMode: 'manual',
        bridgeLines: '  # nothing useful\n',
      );
      final fallbackMap = emptyManual.toNativeOptions();
      expect(fallbackMap['torBridgeMode'], 'auto');
      expect(fallbackMap.containsKey('torBridges'), isFalse);
    });

    test('map round-trip preserves values', () {
      const original = TorOptions(
        country: 'se',
        bridgeMode: 'manual',
        bridgeLines: 'obfs4 1.2.3.4:443 cert=abc',
        directSecs: 60,
        stallSecs: 90,
        bridgeSecs: 240,
      );
      expect(TorOptions.fromMap(original.toMap()), original);
    });
  });

  group('EngineOptionsService', () {
    test('init loads persisted options and startOptions routes by core', () async {
      SharedPreferences.setMockInitialValues({
        EngineOptionsService.prefsKey:
            '{"warp":{"protocol":"wg","scan":"balanced"},"tor":{"country":"de","bridgeMode":"off"}}',
      });
      final service = EngineOptionsService();
      await service.init();
      expect(service.loaded, isTrue);
      expect(service.warp.protocol, 'wg');
      expect(service.warp.scan, 'balanced');
      expect(service.tor.country, 'de');
      expect(service.tor.bridgeMode, 'off');
      expect(
        service.startOptions(EmbeddedCoreKind.warp)['protocol'],
        'wg',
      );
      expect(
        service.startOptions(EmbeddedCoreKind.tor)['torBridgeMode'],
        'off',
      );
      expect(service.startOptions(EmbeddedCoreKind.geph), isEmpty);
      expect(service.startOptions(EmbeddedCoreKind.psiphon), isEmpty);
    });

    test('save, export, import and reset persist through SharedPreferences',
        () async {
      SharedPreferences.setMockInitialValues({});
      final service = EngineOptionsService();
      await service.init();
      expect(service.warp, const WarpOptions());
      expect(service.tor, const TorOptions());

      await service.saveWarp(
        const WarpOptions(protocol: 'gool', exitLoc: 'NL', exitLocSecs: 90),
      );
      await service.saveTor(
        const TorOptions(
          country: 'nl',
          bridgeMode: 'manual',
          bridgeLines: 'obfs4 1.2.3.4:443 cert=x',
        ),
      );

      final backup = service.exportJson();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(EngineOptionsService.prefsKey), isNotNull);

      final restored = EngineOptionsService();
      await restored.init();
      await restored.importJson(backup);
      expect(restored.warp, service.warp);
      expect(restored.tor, service.tor);
      expect(restored.exportJson(), backup);

      final custom = EngineOptionsService();
      await custom.init();
      await custom.importJson(
        '{"warp":{"protocol":"masque","scan":"ironclad"},"tor":{"country":"us"}}',
      );
      expect(custom.warp.scan, 'ironclad');
      expect(custom.tor.country, 'us');
      expect(custom.tor.bridgeMode, 'auto');

      await custom.reset();
      expect(custom.warp, const WarpOptions());
      expect(custom.tor, const TorOptions());
      final persisted = EngineOptionsService();
      await persisted.init();
      expect(persisted.warp, const WarpOptions());
      expect(persisted.tor, const TorOptions());
    });

    test('importJson rejects malformed or non-object JSON', () async {
      SharedPreferences.setMockInitialValues({});
      final service = EngineOptionsService();
      await service.init();
      await expectLater(
        service.importJson('not json'),
        throwsA(isA<FormatException>()),
      );
      await expectLater(
        service.importJson('[]'),
        throwsA(isA<FormatException>()),
      );
    });

    test('corrupt stored preferences fall back to defaults', () async {
      SharedPreferences.setMockInitialValues({
        EngineOptionsService.prefsKey: '{{{broken',
      });
      final service = EngineOptionsService();
      await service.init();
      expect(service.loaded, isTrue);
      expect(service.warp, const WarpOptions());
      expect(service.tor, const TorOptions());
    });
  });
}
