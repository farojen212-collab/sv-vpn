import 'package:flutter_test/flutter_test.dart';

import 'package:takvpn/services/network_doctor_service.dart';

DoctorSample _sample(String ip, int? tcp, int? tls) =>
    DoctorSample(ip: ip, tcpMs: tcp, tlsMs: tls);

void main() {
  group('NetworkDoctorService.expandIpv4Range', () {
    test('expands a /24 without network and broadcast addresses', () {
      final ips = NetworkDoctorService.expandIpv4Range('104.16.0.0/24');
      expect(ips, hasLength(254));
      expect(ips.first, '104.16.0.1');
      expect(ips.last, '104.16.0.254');
      expect(ips, isNot(contains('104.16.0.0')));
      expect(ips, isNot(contains('104.16.0.255')));
    });

    test('accepts a three-octet prefix as /24', () {
      final ips = NetworkDoctorService.expandIpv4Range(' 104.16.1 ');
      expect(ips, hasLength(254));
      expect(ips.first, '104.16.1.1');
      expect(ips.last, '104.16.1.254');
    });

    test('expands /30, /31 and /32 with correct host counts', () {
      expect(
        NetworkDoctorService.expandIpv4Range('192.168.1.0/30'),
        ['192.168.1.1', '192.168.1.2'],
      );
      expect(
        NetworkDoctorService.expandIpv4Range('192.168.1.4/31'),
        ['192.168.1.4', '192.168.1.5'],
      );
      expect(
        NetworkDoctorService.expandIpv4Range('192.168.1.7/32'),
        ['192.168.1.7'],
      );
    });

    test('masks host bits out of the network address', () {
      final ips = NetworkDoctorService.expandIpv4Range('10.0.5.77/29');
      expect(ips, [
        '10.0.5.73',
        '10.0.5.74',
        '10.0.5.75',
        '10.0.5.76',
        '10.0.5.77',
        '10.0.5.78',
      ]);
    });

    test('rejects invalid or too-wide input', () {
      for (final input in [
        '',
        '   ',
        '104.16.0.0/23',
        '104.16.0.0/33',
        '104.16.0.0/abc',
        '104.16.0.0/24/1',
        '104.16.0/24',
        '104.16.0.256/24',
        '104.16.0.-1/24',
        'not-an-ip',
      ]) {
        expect(
          () => NetworkDoctorService.expandIpv4Range(input),
          throwsA(isA<FormatException>()),
          reason: 'input: "$input"',
        );
      }
    });
  });

  group('DoctorTargetResult aggregates', () {
    test('computes loss, min/max/avg and jitter from successful samples', () {
      final result = DoctorTargetResult(
        name: 'target',
        host: 'example.com',
        port: 443,
        tlsHost: 'example.com',
        addresses: const ['93.184.216.34'],
        samples: [
          _sample('93.184.216.34', 10, 20), // 30
          _sample('93.184.216.34', null, null), // failed
          _sample('93.184.216.34', 15, 25), // 40
          _sample('93.184.216.34', 12, 18), // 30
        ],
      );
      expect(result.attempts, 4);
      expect(result.successes, 3);
      expect(result.failures, 1);
      expect(result.lossPercent, 25.0);
      expect(result.minMs, 30);
      expect(result.maxMs, 40);
      expect(result.avgMs, closeTo(100 / 3, 1e-9));
      // |40-30| + |30-40| = 20 over 2 steps => 10.
      expect(result.jitterMs, 10.0);
    });

    test('keeps measurements null when nothing succeeded', () {
      final result = DoctorTargetResult(
        name: 'target',
        host: 'example.com',
        port: 443,
        tlsHost: 'example.com',
        addresses: const [],
        samples: [
          DoctorSample(ip: 'example.com', error: 'timeout'),
          DoctorSample(ip: 'example.com', error: 'refused'),
        ],
      );
      expect(result.attempts, 2);
      expect(result.successes, 0);
      expect(result.lossPercent, 100.0);
      expect(result.minMs, isNull);
      expect(result.maxMs, isNull);
      expect(result.avgMs, isNull);
      expect(result.jitterMs, isNull);
    });

    test('no samples yields null loss and metrics', () {
      final result = DoctorTargetResult(
        name: 'target',
        host: 'example.com',
        port: 443,
        tlsHost: 'example.com',
        addresses: const [],
        samples: const [],
      );
      expect(result.attempts, 0);
      expect(result.lossPercent, isNull);
      expect(result.minMs, isNull);
      expect(result.jitterMs, isNull);
    });

    test('jitter needs at least two successful probes', () {
      final one = DoctorTargetResult(
        name: 'target',
        host: 'example.com',
        port: 443,
        tlsHost: 'example.com',
        addresses: const [],
        samples: [_sample('x', 5, 5)],
      );
      expect(one.minMs, 10);
      expect(one.jitterMs, isNull);
    });
  });

  group('DoctorSample', () {
    test('totalMs requires both TCP and TLS phases', () {
      expect(_sample('x', 10, 20).ok, isTrue);
      expect(_sample('x', 10, 20).totalMs, 30);
      expect(_sample('x', 10, null).ok, isFalse);
      expect(_sample('x', 10, null).totalMs, isNull);
      expect(_sample('x', null, 20).ok, isFalse);
      expect(_sample('x', null, 20).totalMs, isNull);
    });
  });

  test('default targets are real unique HTTPS endpoints', () {
    expect(kDefaultDoctorTargets, isNotEmpty);
    final names = kDefaultDoctorTargets.map((t) => t.name).toSet();
    expect(names.length, kDefaultDoctorTargets.length);
    for (final target in kDefaultDoctorTargets) {
      expect(target.host, isNotEmpty);
      expect(target.port, 443);
      expect(target.tlsHost, isNotEmpty);
    }
    final dnsTarget = kDefaultDoctorTargets.first;
    expect(dnsTarget.host, '1.1.1.1');
    expect(dnsTarget.tlsHost, 'cloudflare.com');
  });

  test('IpScanResult sums TCP and TLS latency', () {
    const result = IpScanResult(ip: '104.16.0.1', tcpMs: 12, tlsMs: 34);
    expect(result.totalMs, 46);
  });
}
