import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:takvpn/services/radar/radar_line.dart';
import 'package:takvpn/services/radar/radar_net.dart';
import 'package:takvpn/services/radar/radar_models.dart';

List<int> _u16(int v) => [(v >> 8) & 0xFF, v & 0xFF];

List<int> _name(String name) {
  final out = <int>[];
  for (final label in name.split('.')) {
    final b = ascii.encode(label);
    out
      ..add(b.length)
      ..addAll(b);
  }
  out.add(0);
  return out;
}

List<int> _header({
  int id = 0x1234,
  int flags = 0x8180,
  int qd = 1,
  int an = 1,
  int ns = 0,
  int ar = 0,
}) =>
    [
      ..._u16(id),
      ..._u16(flags),
      ..._u16(qd),
      ..._u16(an),
      ..._u16(ns),
      ..._u16(ar),
    ];

Uint8List _aResponse({
  int id = 0x1234,
  int flags = 0x8180,
  int an = 1,
  int type = 1,
  List<int> rdata = const [1, 2, 3, 4],
  bool withCname = false,
}) {
  final b = <int>[..._header(id: id, flags: flags, an: an)];
  b.addAll(_name('www.google.com'));
  b.addAll([0, 1, 0, 1]);
  if (withCname) {
    b.addAll([0xC0, 0x0C, 0, 5, 0, 1, 0, 0, 0, 60, 0, 2, 0xC0, 0x0C]);
  }
  b.addAll([0xC0, 0x0C]);
  b.addAll(_u16(type));
  b.addAll([0, 1, 0, 0, 0, 60]);
  b.addAll(_u16(rdata.length));
  b.addAll(rdata);
  return Uint8List.fromList(b);
}

Uint8List _whoamiResponse(
  String text, {
  int id = 0x2222,
  int flags = 0x8180,
  int an = 1,
  int type = 16,
  int? rdlen,
  bool withAnswer = true,
  bool truncate = false,
}) {
  final b = <int>[..._header(id: id, flags: flags, an: an)];
  b.addAll(_name('whoami.cloudflare'));
  b.addAll([0, 16, 0, 3]);
  if (withAnswer) {
    b.addAll([0xC0, 0x0C]);
    b.addAll(_u16(type));
    b.addAll([0, 3, 0, 0, 0, 0]);
    final txt = ascii.encode(text);
    b.addAll(_u16(rdlen ?? (1 + txt.length)));
    b.add(txt.length);
    if (truncate) {
      b.addAll(txt.sublist(0, txt.length - 2));
    } else {
      b.addAll(txt);
    }
  }
  return Uint8List.fromList(b);
}

Uint8List _quicVn({
  int first = 0x80,
  List<int> version = const [0, 0, 0, 0],
  int dcil = 0,
  List<int> scid = const [1, 2, 3, 4, 5, 6, 7, 8],
  int? scil,
  List<int> versions = const [0x0A, 0x0A, 0x0A, 0x0A],
}) =>
    Uint8List.fromList([
      first,
      ...version,
      dcil,
      ...List<int>.filled(dcil, 0xAA),
      scil ?? scid.length,
      ...scid,
      ...versions,
    ]);

void main() {
  group('radarWarpVerified', () {
    test('only a single warp=on/plus line in a 200 counts', () {
      expect(
        radarWarpVerified(
          200,
          'fl=123\nh=www.cloudflare.com\nip=1.1.1.1\nwarp=on\nts=1',
        ),
        isTrue,
      );
      expect(radarWarpVerified(200, 'warp=plus\r\nts=1'), isTrue);
      expect(radarWarpVerified(200, '  warp=on  '), isTrue);

      expect(radarWarpVerified(200, 'warp=off'), isFalse);
      expect(radarWarpVerified(200, 'warp=onx'), isFalse);
      expect(radarWarpVerified(200, 'warp=on\nwarp=on'), isFalse);
      expect(radarWarpVerified(200, 'warp=on\nwarp=plus'), isFalse);
      expect(radarWarpVerified(204, 'warp=on'), isFalse);
      expect(radarWarpVerified(200, ''), isFalse);
      expect(radarWarpVerified(200, 'ip=1.2.3.4'), isFalse);
    });
  });

  group('DNS helpers', () {
    test('radarDnsQuery encodes the header, name and question', () {
      final q = radarDnsQuery(0xABCD, 'www.google.com', 1);
      expect(
        q.sublist(0, 12),
        [0xAB, 0xCD, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0],
      );
      expect(
        q.sublist(12),
        [..._name('www.google.com'), 0, 1, 0, 1],
      );
    });

    test('radarDohAnswerOk accepts a matching A answer', () {
      expect(radarDohAnswerOk(_aResponse(), 0x1234), isTrue);
      expect(
        radarDohAnswerOk(_aResponse(withCname: true, an: 2), 0x1234),
        isTrue,
      );
    });

    test('radarDohAnswerOk rejects mismatches and non-A answers', () {
      expect(radarDohAnswerOk(_aResponse(), 0x1235), isFalse);
      expect(radarDohAnswerOk(_aResponse(flags: 0x0100), 0x1234), isFalse);
      expect(radarDohAnswerOk(_aResponse(flags: 0x8182), 0x1234), isFalse);
      expect(radarDohAnswerOk(_aResponse(an: 0), 0x1234), isFalse);
      // AAAA only, no A record.
      expect(
        radarDohAnswerOk(
          _aResponse(type: 28, rdata: List<int>.filled(16, 0)),
          0x1234,
        ),
        isFalse,
      );
      // Truncated answer data.
      final full = _aResponse();
      expect(
        radarDohAnswerOk(Uint8List.sublistView(full, 0, full.length - 2), 0x1234),
        isFalse,
      );
      expect(radarDohAnswerOk(Uint8List(0), 0x1234), isFalse);
      expect(radarDohAnswerOk(Uint8List(11), 0x1234), isFalse);
      expect(radarDohAnswerOk(radarDnsQuery(0x1234, 'www.google.com', 1), 0x1234),
          isFalse);
    });

    test('radarWhoamiQuery asks CH TXT for whoami.cloudflare', () {
      final q = radarWhoamiQuery(0xABCD);
      final name = _name('whoami.cloudflare');
      expect(
        q.sublist(0, 12),
        [0xAB, 0xCD, 0x01, 0x00, 0, 1, 0, 0, 0, 0, 0, 0],
      );
      expect(q.sublist(12, 12 + name.length), name);
      expect(q.sublist(12 + name.length), [0, 16, 0, 3]);
    });

    test('radarWhoamiOk validates id, reply flags and address text', () {
      expect(radarWhoamiOk(_whoamiResponse('203.0.113.9'), 0x2222), isTrue);
      expect(radarWhoamiOk(_whoamiResponse('2001:db8::1'), 0x2222), isTrue);

      expect(radarWhoamiOk(_whoamiResponse('203.0.113.9', id: 1), 0x2222),
          isFalse);
      expect(
        radarWhoamiOk(_whoamiResponse('203.0.113.9', flags: 0x0100), 0x2222),
        isFalse,
      );
      expect(
        radarWhoamiOk(_whoamiResponse('203.0.113.9', flags: 0x8183), 0x2222),
        isFalse,
      );
      expect(
        radarWhoamiOk(_whoamiResponse('203.0.113.9', an: 0), 0x2222),
        isFalse,
      );
      expect(
        radarWhoamiOk(_whoamiResponse('203.0.113.9', withAnswer: false), 0x2222),
        isFalse,
      );
      expect(
        radarWhoamiOk(_whoamiResponse('203.0.113.9', type: 1), 0x2222),
        isFalse,
      );
      expect(radarWhoamiOk(_whoamiResponse('not-an-ip'), 0x2222), isFalse);
      expect(radarWhoamiOk(_whoamiResponse('203.0.113.9', truncate: true), 0x2222),
          isFalse);
      expect(radarWhoamiOk(null, 0x2222), isFalse);
      expect(radarWhoamiOk(Uint8List(8), 0x2222), isFalse);
      expect(radarWhoamiOk(radarWhoamiQuery(0x2222), 0x2222), isFalse);
    });
  });

  group('STUN helpers', () {
    final token = Uint8List.fromList(List<int>.generate(12, (i) => i + 1));

    test('request has the binding header and token', () {
      final req = radarStunRequest(token);
      expect(req.length, 20);
      expect(req.sublist(0, 8), [0x00, 0x01, 0x00, 0x00, 0x21, 0x12, 0xA4, 0x42]);
      expect(req.sublist(8), token);
    });

    test('radarStunOk checks type, magic cookie and token', () {
      Uint8List resp({int type = 0x0101, List<int>? magic, List<int>? tok, int len = 20}) {
        final b = Uint8List(len < 20 ? 20 : len);
        b[0] = (type >> 8) & 0xFF;
        b[1] = type & 0xFF;
        final m = magic ?? const [0x21, 0x12, 0xA4, 0x42];
        b.setRange(4, 8, m);
        b.setRange(8, 20, tok ?? token);
        return len < 20 ? Uint8List.sublistView(b, 0, len) : b;
      }

      expect(radarStunOk(resp(), token), isTrue);
      expect(radarStunOk(resp(len: 32), token), isTrue);
      expect(radarStunOk(resp(type: 0x0103), token), isFalse);
      expect(radarStunOk(resp(magic: const [0x21, 0x12, 0xA4, 0x43]), token),
          isFalse);
      expect(
        radarStunOk(
          resp(tok: List<int>.generate(12, (i) => i + 2)),
          token,
        ),
        isFalse,
      );
      expect(radarStunOk(resp(len: 19), token), isFalse);
      expect(radarStunOk(null, token), isFalse);
    });
  });

  group('QUIC helpers', () {
    final dcid = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);

    test('probe packet is a padded long-header version-negotiation probe', () {
      final p = radarQuicProbePacket(dcid);
      expect(p.length, 1200);
      expect(p[0], 0xC0);
      expect(p.sublist(1, 5), [0x0A, 0x0A, 0x0A, 0x0A]);
      expect(p[5], 8);
      expect(p.sublist(6, 14), dcid);
      expect(p[14], 0);
      expect(p.sublist(15), everyElement(0));

      final small = radarQuicProbePacket(dcid, size: 16, version: 0x00000001);
      expect(small.length, 16);
      expect(small.sublist(1, 5), [0, 0, 0, 1]);
    });

    test('radarQuicVnOk accepts a version-negotiation reply echoing our id', () {
      expect(radarQuicVnOk(_quicVn(), dcid), isTrue);
      expect(
        radarQuicVnOk(
          _quicVn(versions: const [0x0A, 0x0A, 0x0A, 0x0A, 0, 0, 0, 1]),
          dcid,
        ),
        isTrue,
      );
      // A server that sends its own connection id in DCID is fine too.
      expect(radarQuicVnOk(_quicVn(dcil: 4), dcid), isTrue);
    });

    test('radarQuicVnOk rejects anything that is not a valid VN reply', () {
      expect(radarQuicVnOk(_quicVn(first: 0x40), dcid), isFalse);
      expect(radarQuicVnOk(_quicVn(version: const [0, 0, 0, 1]), dcid), isFalse);
      expect(
        radarQuicVnOk(_quicVn(scid: const [1, 2, 3, 4, 5, 6, 7, 9]), dcid),
        isFalse,
      );
      expect(radarQuicVnOk(_quicVn(scil: 7), dcid), isFalse);
      expect(
        radarQuicVnOk(_quicVn(versions: const [1, 2, 3]), dcid),
        isFalse,
      );
      expect(
        radarQuicVnOk(_quicVn(versions: const [1, 2, 3, 4, 5]), dcid),
        isFalse,
      );
      expect(radarQuicVnOk(null, dcid), isFalse);
      expect(radarQuicVnOk(Uint8List.fromList([0x80, 0, 0, 0, 0]), dcid), isFalse);
      expect(radarQuicVnOk(_quicVn(dcil: 200), dcid), isFalse);
    });
  });

  group('clock skew and addresses', () {
    test('radarClockSkewSeconds reads the Date header', () {
      final now = DateTime.utc(2026, 12, 30, 12, 0, 0);
      final behind = HttpDate.format(now.subtract(const Duration(seconds: 90)));
      expect(radarClockSkewSeconds(behind, now: now), 90);
      final ahead = HttpDate.format(now.add(const Duration(hours: 2)));
      expect(radarClockSkewSeconds(ahead, now: now), -7200);
      expect(radarClockSkewSeconds(behind, now: now.add(const Duration(seconds: 5))), 95);
      expect(radarClockSkewSeconds(null, now: now), isNull);
      expect(radarClockSkewSeconds('', now: now), isNull);
      expect(radarClockSkewSeconds('   ', now: now), isNull);
      expect(radarClockSkewSeconds('not a date', now: now), isNull);
    });

    test('radarIsBogon flags private, special and malformed values', () {
      const bogons = [
        '0.0.0.0',
        '10.0.0.1',
        '10.255.255.255',
        '127.0.0.1',
        '169.254.1.1',
        '172.16.0.1',
        '172.31.255.255',
        '192.168.1.1',
        '100.64.0.1',
        '100.127.255.255',
        '192.0.0.1',
        '192.0.2.1',
        '198.18.0.1',
        '198.19.255.255',
        '198.51.100.7',
        '203.0.113.9',
        '224.0.0.1',
        '240.0.0.1',
        '::',
        '::1',
        'fc00::1',
        'fd12:3456::1',
        'fe80::1',
        'ff02::1',
        '2001:db8::1',
        '::ffff:192.168.1.1',
        '::ffff:10.0.0.1',
      ];
      for (final ip in bogons) {
        expect(radarIsBogon(ip), isTrue, reason: ip);
      }

      const publicOnes = [
        '1.1.1.1',
        '8.8.8.8',
        '8.8.4.4',
        '9.9.9.9',
        '172.32.0.1',
        '100.63.255.255',
        '100.128.0.1',
        '142.250.185.68',
        '151.101.1.69',
        '2606:4700:4700::1111',
        '2001:4860:4860::8888',
        '::ffff:8.8.8.8',
      ];
      for (final ip in publicOnes) {
        expect(radarIsBogon(ip), isFalse, reason: ip);
      }

      expect(radarIsBogon('not-an-ip'), isFalse);
      expect(radarIsBogon(''), isFalse);
      expect(radarIsBogon(' 8.8.8.8 '), isFalse);
    });
  });

  group('statistics', () {
    test('radarMedian picks the upper middle value', () {
      expect(radarMedian(const []), isNull);
      expect(radarMedian(const [7]), 7);
      expect(radarMedian(const [3, 1, 2]), 2);
      expect(radarMedian(const [4, 1, 3, 2]), 3);
      expect(radarMedian(const [10, 20, 30, 40, 50]), 30);
    });

    test('radarP95 is nearest-rank without interpolation', () {
      expect(radarP95(const []), isNull);
      expect(radarP95(const [42]), 42);
      expect(radarP95(List<int>.generate(10, (i) => i + 1)), 9);
      expect(radarP95(List<int>.generate(20, (i) => i + 1)), 19);
      expect(radarP95(List<int>.generate(100, (i) => i + 1)), 95);
      // Same formula as MLM Scout: sorted[((length - 1) * 95) ~/ 100].
      expect(radarP95(const [5, 1, 3]), 3);
    });
  });

  group('radarSnapshotFromInfo', () {
    test('null info means offline with no known network name', () {
      final s = radarSnapshotFromInfo(null);
      expect(s.online, isFalse);
      expect(s.vpnActive, isFalse);
      expect(s.cellular, isFalse);
      expect(s.netType, isNull);
      expect(s.operator, isNull);
      expect(s.metered, isNull);
      expect(s.hasV4, isTrue);
      expect(s.hasV6, isFalse);
      expect(s.facts.v4, isNull);
      expect(s.facts.v6, FamState.none);
      expect(s.label, 'شبکه');
      expect(s.netKey, '-|');
    });

    test('cell keeps the operator, Wi-Fi ignores it', () {
      final cell = radarSnapshotFromInfo({
        'online': true,
        'netType': 'cell',
        'operator': ' MCI ',
        'metered': true,
        'validated': true,
        'captive': false,
        'privateDns': true,
        'hasV4': true,
        'hasV6': false,
        'vpnActive': false,
      });
      expect(cell.online, isTrue);
      expect(cell.cellular, isTrue);
      expect(cell.netType, 'cell');
      expect(cell.operator, 'MCI');
      expect(cell.metered, isTrue);
      expect(cell.hasV4, isTrue);
      expect(cell.hasV6, isFalse);
      expect(cell.facts.validated, isTrue);
      expect(cell.facts.captive, isFalse);
      expect(cell.facts.privateDns, isTrue);
      expect(cell.facts.v4, isNull);
      expect(cell.facts.v6, FamState.none);
      expect(cell.label, 'MCI');
      expect(cell.netKey, 'cell|MCI');

      final wifi = radarSnapshotFromInfo({
        'online': true,
        'netType': 'wifi',
        'operator': 'MCI',
        'hasV4': false,
        'hasV6': true,
        'vpnActive': true,
      });
      expect(wifi.cellular, isFalse);
      expect(wifi.operator, isNull);
      expect(wifi.hasV4, isFalse);
      expect(wifi.hasV6, isTrue);
      expect(wifi.facts.v4, FamState.none);
      expect(wifi.facts.v6, isNull);
      expect(wifi.vpnActive, isTrue);
      expect(wifi.label, 'Wi-Fi');
      expect(wifi.netKey, 'wifi|');
    });

    test('unknown/malformed fields fall back honestly', () {
      final s = radarSnapshotFromInfo({
        'online': 'yes',
        'netType': '5g',
        'operator': '',
        'metered': 'no',
        'hasV4': null,
        'hasV6': true,
        'vpnActive': 1,
      });
      expect(s.online, isFalse);
      expect(s.netType, isNull);
      expect(s.operator, isNull);
      expect(s.metered, isNull);
      expect(s.hasV4, isFalse);
      expect(s.hasV6, isTrue);
      expect(s.vpnActive, isFalse);
      expect(s.netKey, '-|');

      final emptyOperator = radarSnapshotFromInfo({
        'online': true,
        'netType': 'cell',
        'operator': '   ',
        'hasV4': true,
        'hasV6': null,
      });
      expect(emptyOperator.operator, isNull);
      expect(emptyOperator.label, 'اینترنت همراه');
      expect(emptyOperator.netKey, 'cell|');
      expect(emptyOperator.hasV6, isFalse);

      final ethernet = radarSnapshotFromInfo({
        'online': true,
        'netType': 'ethernet',
        'operator': 'X',
      });
      expect(ethernet.netType, 'ethernet');
      expect(ethernet.operator, isNull);
      expect(ethernet.label, 'Ethernet');
      expect(ethernet.hasV4, isTrue);
    });

    test('radarLineSnapshot uses the injected reader and survives errors', () async {
      final s = await radarLineSnapshot(networkInfo: () async => {
            'online': true,
            'netType': 'cell',
            'operator': 'Irancell',
            'hasV4': true,
            'hasV6': true,
          });
      expect(s.label, 'Irancell');
      expect(s.hasV4, isTrue);
      expect(s.hasV6, isTrue);

      final failed = await radarLineSnapshot(
        networkInfo: () async => throw StateError('no bridge'),
      );
      expect(failed.online, isFalse);
      expect(failed.netKey, '-|');
    });
  });
}
