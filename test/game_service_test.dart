import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:takvpn/services/game_service.dart';

Uint8List _response({
  int id = 0x1234,
  String domain = 'example.com',
  List<String> ips = const ['1.2.3.4'],
  int flags = 0x8180,
  int? answerCount,
}) {
  final query = DnsWire.buildAQuery(domain, id: id);
  final builder = BytesBuilder();
  final header = ByteData(12)
    ..setUint16(0, id)
    ..setUint16(2, flags)
    ..setUint16(4, 1)
    ..setUint16(6, answerCount ?? ips.length)
    ..setUint16(8, 0)
    ..setUint16(10, 0);
  builder.add(header.buffer.asUint8List());
  builder.add(query.sublist(12));
  for (final ip in ips) {
    builder.add(const [0xC0, 0x0C, 0x00, 0x01, 0x00, 0x01, 0, 0, 0, 60, 0, 4]);
    builder.add(ip.split('.').map(int.parse).toList());
  }
  return builder.toBytes();
}

void main() {
  group('DnsWire.buildAQuery', () {
    test('builds a recursive A/IN query for a domain', () {
      final packet = DnsWire.buildAQuery('Example.COM', id: 0xBEEF);
      expect(
        packet,
        [
          0xBE, 0xEF, // ID
          0x01, 0x00, // RD flag
          0x00, 0x01, // QDCOUNT
          0x00, 0x00, // ANCOUNT
          0x00, 0x00, // NSCOUNT
          0x00, 0x00, // ARCOUNT
          7, ...'example'.codeUnits,
          3, ...'com'.codeUnits,
          0, // root label
          0x00, 0x01, // QTYPE A
          0x00, 0x01, // QCLASS IN
        ],
      );
    });

    test('rejects empty, empty-label and overlong names', () {
      expect(() => DnsWire.buildAQuery('', id: 1), throwsFormatException);
      expect(() => DnsWire.buildAQuery('   ', id: 1), throwsFormatException);
      expect(
        () => DnsWire.buildAQuery('a..b', id: 1),
        throwsFormatException,
      );
      expect(
        () => DnsWire.buildAQuery('${'a' * 64}.com', id: 1),
        throwsFormatException,
      );
      final labels = List.generate(60, (_) => 'abcde').join('.');
      expect(labels.length, greaterThan(253));
      expect(
        () => DnsWire.buildAQuery(labels, id: 1),
        throwsFormatException,
      );
    });
  });

  group('DnsWire.parseAResponse', () {
    test('parses compressed A records and deduplicates them', () {
      final packet = _response(ips: const ['1.2.3.4', '5.6.7.8', '1.2.3.4']);
      expect(
        DnsWire.parseAResponse(
          packet,
          expectedId: 0x1234,
          expectedDomain: 'EXAMPLE.com',
        ),
        ['1.2.3.4', '5.6.7.8'],
      );
    });

    test('returns an empty list for NODATA responses', () {
      final packet = _response(ips: const []);
      expect(
        DnsWire.parseAResponse(packet, expectedId: 0x1234),
        isEmpty,
      );
    });

    test('skips non-A answers while keeping their RDATA in sync', () {
      final query = DnsWire.buildAQuery('example.com', id: 7);
      final builder = BytesBuilder();
      final header = ByteData(12)
        ..setUint16(0, 7)
        ..setUint16(2, 0x8180)
        ..setUint16(4, 1)
        ..setUint16(6, 2);
      builder.add(header.buffer.asUint8List());
      builder.add(query.sublist(12));
      // CNAME answer with a compressed target: 2 + 10 + 4 bytes.
      builder.add(const [
        0xC0, 0x0C, // name pointer
        0x00, 0x05, // TYPE CNAME
        0x00, 0x01, // CLASS IN
        0, 0, 0, 60, // TTL
        0x00, 0x04, // RDLENGTH
        0xC0, 0x0C, 0x00, 0x00, // opaque rdata
      ]);
      builder.add(const [0xC0, 0x0C, 0x00, 0x01, 0x00, 0x01, 0, 0, 0, 60, 0, 4]);
      builder.add([9, 9, 9, 9]);
      expect(
        DnsWire.parseAResponse(
          builder.toBytes(),
          expectedId: 7,
          expectedDomain: 'example.com',
        ),
        ['9.9.9.9'],
      );
    });

    test('rejects malformed or mismatched packets', () {
      final valid = _response();
      expect(
        () => DnsWire.parseAResponse(Uint8List.fromList([1, 2, 3])),
        throwsFormatException,
      );
      expect(
        () => DnsWire.parseAResponse(valid, expectedId: 0x9999),
        throwsFormatException,
      );
      expect(
        () => DnsWire.parseAResponse(valid, expectedDomain: 'other.com'),
        throwsFormatException,
      );
      expect(
        () => DnsWire.parseAResponse(_response(flags: 0x0180)),
        throwsFormatException,
      );
      expect(
        () => DnsWire.parseAResponse(_response(flags: 0x8183)),
        throwsFormatException,
      );
      expect(
        () => DnsWire.parseAResponse(
          Uint8List.sublistView(valid, 0, valid.length - 2),
        ),
        throwsFormatException,
      );
      expect(
        () => DnsWire.parseAResponse(_response(answerCount: 1, ips: const [])),
        throwsFormatException,
      );
    });
  });

  group('Game databases', () {
    test('17 unique DNS resolvers across the three categories', () {
      expect(kGameDnsServers, hasLength(17));
      expect(
        kGameDnsServers.map((s) => s.ip).toSet(),
        hasLength(kGameDnsServers.length),
      );
      expect(
        kGameDnsServers
            .where((s) => s.category == DnsCategory.gamingIr)
            .length,
        5,
      );
      expect(
        kGameDnsServers
            .where((s) => s.category == DnsCategory.bypassIr)
            .length,
        9,
      );
      expect(
        kGameDnsServers
            .where((s) => s.category == DnsCategory.publicIntl)
            .length,
        3,
      );
      for (final server in kGameDnsServers) {
        expect(server.name, isNotEmpty);
        expect(
          server.ip.split('.'),
          everyElement(matches(RegExp(r'^\d{1,3}$'))),
        );
      }
    });

    test('game catalog has unique ids, packages and valid real endpoints', () {
      expect(kGames, hasLength(15));
      expect(kGames.map((g) => g.id).toSet(), hasLength(kGames.length));
      final packages = <String>[];
      for (final game in kGames) {
        expect(game.name, isNotEmpty);
        expect(game.packageName, isNotEmpty);
        packages.add(game.packageName);
        packages.addAll(game.alternatePackages);
        expect(game.servers, isNotEmpty, reason: game.id);
        for (final server in game.servers) {
          expect(server.endpoints, isNotEmpty, reason: game.id);
          expect(server.port, inInclusiveRange(1, 65535));
          expect(
            ['ME', 'EU', 'AS'],
            contains(server.region),
            reason: game.id,
          );
          for (final host in server.endpoints) {
            expect(host, isNotEmpty);
            expect(host.contains(' '), isFalse);
          }
        }
      }
      expect(packages.toSet(), hasLength(packages.length));
    });
  });

  group('GamePingResult', () {
    test('computes min and average over successful samples only', () {
      const result = GamePingResult(
        region: 'EU',
        host: 'example.com',
        port: 27015,
        samples: [40, null, 60, 80],
      );
      expect(result.attempts, 4);
      expect(result.successes, 3);
      expect(result.minMs, 40);
      expect(result.avgMs, 60.0);
      expect(result.regionLabel, 'اروپا');
    });

    test('keeps latency null when every probe failed', () {
      const result = GamePingResult(
        region: 'ME',
        host: 'example.com',
        port: 443,
        samples: [null, null],
      );
      expect(result.successes, 0);
      expect(result.minMs, isNull);
      expect(result.avgMs, isNull);
      expect(result.regionLabel, 'خاورمیانه');
    });
  });
}
