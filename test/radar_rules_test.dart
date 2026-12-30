import 'package:flutter_test/flutter_test.dart';

import 'package:takvpn/services/radar/radar_models.dart';

RadarVariantResult variant(
  String id,
  RadarStatus status, {
  RadarNumbers numbers = const RadarNumbers(),
  bool full = true,
  int at = 0,
  String? reason,
  RadarFam fam = RadarFam.auto,
  RadarStep? failedAt,
}) =>
    RadarVariantResult(
      id: id,
      label: id,
      status: status,
      numbers: numbers,
      full: full,
      at: at,
      reason: reason,
      fam: fam,
      failedAt: failedAt,
    );

void main() {
  group('JSON round trips', () {
    test('RadarNumbers keeps every measured value and omits nulls', () {
      const n = RadarNumbers(
        connectMs: 1200,
        latencyMs: 310,
        latencyP95Ms: 520,
        stabilityOk: 5,
        stabilityTotal: 6,
        mbps: 3.4,
        speedBytes: 1048576,
        speedApprox: true,
        filtered: RadarTri.yes,
        exitCountry: 'DE',
        speedAttempted: true,
      );
      final json = n.toJson();
      expect(json['c'], 1200);
      expect(json['l'], 310);
      expect(json['l95'], 520);
      expect(json['so'], 5);
      expect(json['st'], 6);
      expect(json['m'], 3.4);
      expect(json['sb'], 1048576);
      expect(json['sa'], true);
      expect(json['sd'], true);
      expect(json['f'], 'yes');
      expect(json['x'], 'DE');

      final back = RadarNumbers.fromJson(json);
      expect(back.connectMs, 1200);
      expect(back.latencyMs, 310);
      expect(back.latencyP95Ms, 520);
      expect(back.stabilityOk, 5);
      expect(back.stabilityTotal, 6);
      expect(back.mbps, 3.4);
      expect(back.speedBytes, 1048576);
      expect(back.speedApprox, isTrue);
      expect(back.filtered, RadarTri.yes);
      expect(back.exitCountry, 'DE');
      expect(back.speedAttempted, isTrue);
      expect(back.jitterMs, 210);
      expect(back.stabilityRate, closeTo(5 / 6, 1e-9));

      // Null means not measured, never zero.
      const empty = RadarNumbers();
      expect(empty.toJson().keys, ['f']);
      expect(empty.jitterMs, isNull);
      expect(empty.stabilityRate, isNull);
      final emptyBack = RadarNumbers.fromJson(empty.toJson());
      expect(emptyBack.latencyMs, isNull);
      expect(emptyBack.mbps, isNull);
      expect(emptyBack.filtered, RadarTri.unknown);
      expect(RadarNumbers.fromJson(null).connectMs, isNull);
    });

    test('RadarVariantResult keeps label, family, evidence and reason', () {
      final v = RadarVariantResult(
        id: 'v4',
        label: 'IPv4',
        fam: RadarFam.v4,
        status: RadarStatus.weak,
        reason: 'ناپایدار',
        failedAt: RadarStep.measuring,
        numbers: const RadarNumbers(latencyMs: 900, stabilityOk: 2, stabilityTotal: 6),
        detail: 'server-1',
        at: 1234,
        full: false,
      );
      final back = RadarVariantResult.fromJson(v.toJson());
      expect(back.id, 'v4');
      expect(back.label, 'IPv4');
      expect(back.fam, RadarFam.v4);
      expect(back.status, RadarStatus.weak);
      expect(back.reason, 'ناپایدار');
      expect(back.failedAt, RadarStep.measuring);
      expect(back.numbers.latencyMs, 900);
      expect(back.detail, 'server-1');
      expect(back.at, 1234);
      expect(back.full, isFalse);
    });

    test('RadarMethodResult with variants survives toJson/fromJson', () {
      final m = RadarMethodResult(
        id: 'warp',
        status: RadarStatus.works,
        reason: null,
        variants: [
          variant(
            'warp',
            RadarStatus.works,
            numbers: const RadarNumbers(latencyMs: 250, mbps: 9.5),
          ),
        ],
        pending: 0,
        updatedAt: 555,
      );
      final back = RadarMethodResult.fromJson(m.toJson());
      expect(back.id, 'warp');
      expect(back.status, RadarStatus.works);
      expect(back.variants, hasLength(1));
      expect(back.best?.numbers.mbps, 9.5);
      expect(back.updatedAt, 555);
    });

    test('RadarRun and LineFacts survive toJson/fromJson', () {
      final run = RadarRun(
        id: 'r1',
        netKey: 'cell|MCI',
        netLabel: 'MCI',
        startedAt: 1000,
        finishedAt: 2000,
        end: RadarEndReason.done,
        line: const LineFacts(
          netType: 'cell',
          operator: 'MCI',
          metered: true,
          validated: true,
          captive: false,
          privateDns: false,
          intl: RadarTri.yes,
          domestic: RadarTri.yes,
          v4: FamState.works,
          v6: FamState.none,
          v4Ms: 80,
          tcpOk: 5,
          tcpTotal: 8,
          tcpMs: 120,
          udp: RadarTri.no,
          udpWhy: 'بی‌جواب',
          quic: RadarTri.no,
          dnsMs: 42,
          dnsTampered: RadarTri.no,
          doh: RadarTri.yes,
          tlsMs: 210,
          sniFilter: RadarTri.yes,
          http: RadarTri.yes,
          httpTampered: RadarTri.no,
          https: RadarTri.yes,
          rttMs: 95,
          clockSkewS: 3,
          mbps: 7.25,
        ),
        methods: {
          'warp': RadarMethodResult(
            id: 'warp',
            status: RadarStatus.works,
            variants: [variant('warp', RadarStatus.works)],
            updatedAt: 1500,
          ),
          'tor': const RadarMethodResult(
            id: 'tor',
            status: RadarStatus.failed,
            reason: 'وصل نشد',
          ),
        },
        pausedLabel: 'WARP',
        restored: true,
      );
      final back = RadarRun.fromJson(run.toJson());
      expect(back.id, 'r1');
      expect(back.netKey, 'cell|MCI');
      expect(back.netLabel, 'MCI');
      expect(back.startedAt, 1000);
      expect(back.finishedAt, 2000);
      expect(back.end, RadarEndReason.done);
      expect(back.partial, isFalse);
      expect(back.pausedLabel, 'WARP');
      expect(back.restored, isTrue);
      expect(back.methods.keys, containsAll(['warp', 'tor']));
      expect(back.methods['tor']!.reason, 'وصل نشد');

      final l = back.line;
      expect(l.netType, 'cell');
      expect(l.operator, 'MCI');
      expect(l.metered, isTrue);
      expect(l.validated, isTrue);
      expect(l.captive, isFalse);
      expect(l.privateDns, isFalse);
      expect(l.intl, RadarTri.yes);
      expect(l.domestic, RadarTri.yes);
      expect(l.v4, FamState.works);
      expect(l.v6, FamState.none);
      expect(l.v4Ms, 80);
      expect(l.v6Ms, isNull);
      expect(l.tcpOk, 5);
      expect(l.tcpTotal, 8);
      expect(l.tcpMs, 120);
      expect(l.udp, RadarTri.no);
      expect(l.udpWhy, 'بی‌جواب');
      expect(l.quic, RadarTri.no);
      expect(l.dnsMs, 42);
      expect(l.dnsTampered, RadarTri.no);
      expect(l.doh, RadarTri.yes);
      expect(l.tlsMs, 210);
      expect(l.sniFilter, RadarTri.yes);
      expect(l.http, RadarTri.yes);
      expect(l.httpTampered, RadarTri.no);
      expect(l.https, RadarTri.yes);
      expect(l.rttMs, 95);
      expect(l.clockSkewS, 3);
      expect(l.mbps, 7.25);
    });

    test('partial run and unknown enum values fall back safely', () {
      final run = RadarRun.fromJson({
        'id': 'r2',
        'nl': 'Wi-Fi',
        'st': 10,
        'end': 'networkChanged',
        'm': [
          {'id': 'warp', 's': 'something-new'},
        ],
      });
      expect(run.end, RadarEndReason.networkChanged);
      expect(run.partial, isTrue);
      expect(run.netKey, '');
      expect(run.finishedAt, isNull);
      expect(run.methods['warp']!.status, RadarStatus.inconclusive);
      expect(RadarStatus.parse(null), RadarStatus.inconclusive);
      expect(RadarFam.parse('weird'), RadarFam.auto);
      expect(RadarTri.parse('weird'), isNull);
      expect(FamState.parse('weird'), isNull);
      expect(RadarEndReason.parse('weird'), isNull);
      expect(RadarStep.parse('weird'), isNull);
    });
  });

  group('labels and formatting', () {
    test('every registered method has metadata in the fixed order', () {
      expect(
        kRadarMethods.map((m) => m.id).toList(),
        ['warp', 'psiphon', 'singbox', 'openvpn', 'urnetwork', 'lantern', 'geph', 'tor'],
      );
      expect(kRadarMethods.every((m) => m.kind == RadarMethodKind.tunnel), isTrue);
      expect(radarMethodInfo('warp')?.title, 'WARP');
      expect(radarMethodInfo('nope'), isNull);
      expect(radarMethodTitle('nope'), 'nope');
    });

    test('Persian status and step words', () {
      expect(radarStatusLabel(RadarStatus.works), 'کار می‌کند');
      expect(radarStatusLabel(RadarStatus.weak), 'ضعیف');
      expect(radarStatusLabel(RadarStatus.failed), 'کار نمی‌کند');
      expect(radarStatusLabel(RadarStatus.needsSetup), 'راه‌اندازی نشده');
      expect(radarStatusLabel(RadarStatus.notApplicable), 'مناسب این اینترنت نیست');
      expect(radarStatusLabel(RadarStatus.inconclusive), 'نامشخص');
      expect(RadarStatus.works.finished, isTrue);
      expect(RadarStatus.checking.finished, isFalse);
      expect(RadarStatus.works.healthy, isTrue);
      expect(RadarStatus.weak.healthy, isTrue);
      expect(RadarStatus.failed.healthy, isFalse);

      expect(radarStepLabel(null), 'آماده‌سازی');
      expect(radarStepLabel(RadarStep.preparing), 'آماده‌سازی');
      expect(radarStepLabel(RadarStep.connecting), 'در حال اتصال');
      expect(radarStepLabel(RadarStep.measuring), 'سنجش');
    });

    test('network labels never invent a name', () {
      expect(radarNetLabel(const LineFacts(netType: 'wifi')), 'Wi-Fi');
      expect(radarNetLabel(const LineFacts(netType: 'cell', operator: 'MCI')), 'MCI');
      expect(radarNetLabel(const LineFacts(netType: 'cell')), 'اینترنت همراه');
      expect(radarNetLabel(const LineFacts(netType: 'ethernet')), 'Ethernet');
      expect(radarNetLabel(const LineFacts(netType: 'other')), 'شبکه');
      expect(radarNetLabel(const LineFacts()), 'شبکه');
    });

    test('number formatters return null for unmeasured values', () {
      expect(formatMs(null), isNull);
      expect(formatMs(123), '123 ms');
      expect(formatMbps(null), isNull);
      expect(formatMbps(12.345), '12.3 Mbps');
      expect(formatStability(const RadarNumbers()), isNull);
      expect(formatStability(const RadarNumbers(stabilityOk: 5, stabilityTotal: 6)), '5 از 6');
      expect(formatMmss(0), '0:00');
      expect(formatMmss(65000), '1:05');
      expect(formatMmss(3600000), '60:00');
      final now = DateTime.utc(2026, 12, 30, 12).millisecondsSinceEpoch;
      expect(formatAgo(now - 10000, now: now), 'همین الان');
      expect(formatAgo(now - 5 * 60000, now: now), '5 دقیقه پیش');
      expect(formatAgo(now - 3 * 3600000, now: now), '3 ساعت پیش');
      expect(formatAgo(now - 2 * 86400000, now: now), '2 روز پیش');
      // Future timestamps clamp to "just now".
      expect(formatAgo(now + 60000, now: now), 'همین الان');
    });

    test('country flags and labels', () {
      expect(countryFlag('us'), '🇺🇸');
      expect(countryFlag('DE'), '🇩🇪');
      expect(countryFlag(null), '');
      expect(countryFlag('USA'), '');
      expect(countryFlag('12'), '');
      expect(countryLabel('ir'), '🇮🇷 IR');
      expect(countryLabel('bad'), '');
      expect(countryLabel(null), '');
    });
  });

  group('radarMethodLine', () {
    test('shows live step while checking', () {
      const m = RadarMethodResult(
        id: 'warp',
        status: RadarStatus.checking,
        step: RadarStep.measuring,
        stepNote: 'سنجش تأخیر…',
      );
      expect(radarMethodLine(m), 'سنجش · سنجش تأخیر…');
    });

    test('shows measured numbers when healthy', () {
      final m = RadarMethodResult(
        id: 'warp',
        status: RadarStatus.works,
        variants: [
          variant(
            'warp',
            RadarStatus.works,
            numbers: const RadarNumbers(
              latencyMs: 120,
              stabilityOk: 6,
              stabilityTotal: 6,
              mbps: 12.34,
              exitCountry: 'DE',
            ),
          ),
        ],
      );
      expect(
        radarMethodLine(m),
        'تأخیر 120 ms · پایداری 6 از 6 · 12.3 Mbps · 🇩🇪',
      );
    });

    test('puts the weakness first and never shows zeros for nulls', () {
      final weak = RadarMethodResult(
        id: 'warp',
        status: RadarStatus.weak,
        reason: 'سرعت خیلی کم است',
        variants: [
          variant(
            'warp',
            RadarStatus.weak,
            numbers: const RadarNumbers(latencyMs: 800, mbps: 0.2),
          ),
        ],
      );
      expect(radarMethodLine(weak), 'سرعت خیلی کم است · تأخیر 800 ms · 0.2 Mbps');

      final failed = RadarMethodResult(
        id: 'tor',
        status: RadarStatus.failed,
        reason: 'وصل شد ولی داده‌ای رد نشد',
      );
      expect(radarMethodLine(failed), 'وصل شد ولی داده‌ای رد نشد');
    });

    test('empty measurements stay empty instead of turning into 0', () {
      final m = RadarMethodResult(
        id: 'warp',
        status: RadarStatus.works,
        variants: [variant('warp', RadarStatus.works)],
      );
      expect(radarMethodLine(m), '');
    });
  });

  group('lineChips', () {
    test('unmeasured facts are pending, not false', () {
      final chips = lineChips(const LineFacts());
      expect(chips, hasLength(9));
      expect(chips.every((c) => c.pending), isTrue);
      expect(chips.map((c) => c.label).toList(), [
        'شبکه',
        'IPv4',
        'IPv6',
        'UDP',
        'QUIC',
        'DNS',
        'فیلتر نام سایت',
        'تأخیر خط',
        'سرعت مستقیم',
      ]);
    });

    test('values and good/bad flags follow the tri-state facts', () {
      final chips = lineChips(
        const LineFacts(
          netType: 'wifi',
          v4: FamState.works,
          v6: FamState.broken,
          udp: RadarTri.no,
          quic: RadarTri.yes,
          dnsTampered: RadarTri.no,
          sniFilter: RadarTri.yes,
          rttMs: 45,
          mbps: 12.34,
        ),
      );
      LineChipData by(String label) => chips.firstWhere((c) => c.label == label);
      expect(by('شبکه').value, 'Wi-Fi');
      expect(by('شبکه').good, isNull);
      expect(by('IPv4').value, '✓');
      expect(by('IPv4').good, isTrue);
      expect(by('IPv6').value, 'کار نمی‌کند');
      expect(by('IPv6').good, isFalse);
      expect(by('UDP').value, 'بسته');
      expect(by('UDP').good, isFalse);
      expect(by('QUIC').value, 'کار می‌کند');
      expect(by('QUIC').good, isTrue);
      expect(by('DNS').value, 'سالم');
      expect(by('DNS').good, isTrue);
      expect(by('فیلتر نام سایت').value, 'دارد');
      expect(by('فیلتر نام سایت').good, isFalse);
      expect(by('تأخیر خط').value, '45 ms');
      expect(by('تأخیر خط').pending, isFalse);
      expect(by('سرعت مستقیم').value, '12.3 Mbps');
      expect(by('سرعت مستقیم').pending, isFalse);
    });

    test('tampered DNS, unknown answers and missing IPv6', () {
      final chips = lineChips(
        const LineFacts(
          netType: 'cell',
          operator: 'MCI',
          v4: FamState.works,
          v6: FamState.none,
          udp: RadarTri.unknown,
          dnsTampered: RadarTri.yes,
          sniFilter: RadarTri.no,
        ),
      );
      LineChipData by(String label) => chips.firstWhere((c) => c.label == label);
      expect(by('شبکه').value, 'MCI');
      expect(by('IPv6').value, 'ندارد');
      expect(by('IPv6').good, isNull);
      expect(by('UDP').value, 'نامشخص');
      expect(by('UDP').good, isNull);
      expect(by('DNS').value, 'دستکاری‌شده');
      expect(by('DNS').good, isFalse);
      expect(by('فیلتر نام سایت').value, 'ندارد');
      expect(by('فیلتر نام سایت').good, isTrue);
    });
  });

  group('radarRank and radarAggregate', () {
    test('rank prefers real answers over setup problems', () {
      expect(radarRank(RadarStatus.works), lessThan(radarRank(RadarStatus.weak)));
      expect(radarRank(RadarStatus.weak), lessThan(radarRank(RadarStatus.checking)));
      expect(radarRank(RadarStatus.checking), lessThan(radarRank(RadarStatus.waiting)));
      expect(radarRank(RadarStatus.failed), lessThan(radarRank(RadarStatus.needsSetup)));
      expect(radarRank(RadarStatus.notInstalled), lessThan(radarRank(RadarStatus.upcoming)));
    });

    test('one working variant is enough for "works"', () {
      final vs = [
        variant('a', RadarStatus.failed),
        variant('b', RadarStatus.works),
      ];
      expect(radarAggregate(vs, 0), RadarStatus.works);
      expect(radarAggregate(vs, 3), RadarStatus.works);
    });

    test('weak beats pending, but pending beats a first failure', () {
      expect(
        radarAggregate([variant('a', RadarStatus.weak)], 1),
        RadarStatus.weak,
      );
      expect(
        radarAggregate([variant('a', RadarStatus.failed)], 1),
        RadarStatus.waiting,
      );
      expect(radarAggregate(const [], 0), RadarStatus.waiting);
      expect(radarAggregate(const [], 2), RadarStatus.waiting);
    });

    test('most telling failure wins when nothing is pending', () {
      // Same rank as MLM Scout: an incomplete test says inconclusive rather
      // than guessing; a failed panel outweighs one that is not set up.
      expect(
        radarAggregate([
          variant('a', RadarStatus.needsSetup),
          variant('b', RadarStatus.failed),
          variant('c', RadarStatus.inconclusive),
        ], 0),
        RadarStatus.inconclusive,
      );
      expect(
        radarAggregate([
          variant('a', RadarStatus.needsSetup),
          variant('b', RadarStatus.failed),
        ], 0),
        RadarStatus.failed,
      );
      expect(
        radarAggregate([
          variant('a', RadarStatus.cancelled),
          variant('b', RadarStatus.inconclusive),
        ], 0),
        RadarStatus.cancelled,
      );
    });
  });

  group('radarRepresentative', () {
    test('empty list has no representative', () {
      expect(radarRepresentative(const []), isNull);
    });

    test('healthy full measurement beats weak and handshake-only', () {
      final r = radarRepresentative([
        variant('weak', RadarStatus.weak, numbers: const RadarNumbers(mbps: 99)),
        variant('partial', RadarStatus.works, full: false),
        variant('full', RadarStatus.works, numbers: const RadarNumbers(mbps: 2)),
      ]);
      expect(r?.id, 'full');
    });

    test('compares throughput before delay, then newer result', () {
      final r = radarRepresentative([
        variant('slow', RadarStatus.works, numbers: const RadarNumbers(mbps: 2, latencyMs: 50)),
        variant('fast', RadarStatus.works, numbers: const RadarNumbers(mbps: 8, latencyMs: 300)),
      ]);
      expect(r?.id, 'fast');

      final same = radarRepresentative([
        variant(
          'older',
          RadarStatus.works,
          numbers: const RadarNumbers(mbps: 5, latencyMs: 120),
          at: 10,
        ),
        variant(
          'newer',
          RadarStatus.works,
          numbers: const RadarNumbers(mbps: 5, latencyMs: 120),
          at: 20,
        ),
      ]);
      expect(same?.id, 'newer');

      final lower = radarRepresentative([
        variant('hi', RadarStatus.works, numbers: const RadarNumbers(latencyMs: 250)),
        variant('lo', RadarStatus.works, numbers: const RadarNumbers(latencyMs: 80)),
      ]);
      expect(lower?.id, 'lo');
    });
  });

  group('radarWeakness', () {
    test('healthy numbers have no weakness', () {
      const n = RadarNumbers(
        filtered: RadarTri.yes,
        exitCountry: 'DE',
        stabilityOk: 6,
        stabilityTotal: 6,
        latencyMs: 400,
        mbps: 5,
      );
      expect(radarWeakness(RadarMethodKind.tunnel, n), isNull);
      // Unmeasured values never invent a weakness.
      expect(radarWeakness(RadarMethodKind.tunnel, const RadarNumbers()), isNull);
    });

    test('filtered site not opening makes a tunnel weak', () {
      expect(
        radarWeakness(
          RadarMethodKind.tunnel,
          const RadarNumbers(filtered: RadarTri.no),
        ),
        RadarWeakness.noFiltered,
      );
      // Anti-sanction methods are not required to open the filtered site.
      expect(
        radarWeakness(
          RadarMethodKind.antisanction,
          const RadarNumbers(filtered: RadarTri.no, exitCountry: 'IR'),
          requireForeignExit: false,
        ),
        isNull,
      );
    });

    test('Iran exit is weak for tunnels, not for unfilter methods', () {
      expect(
        radarWeakness(
          RadarMethodKind.tunnel,
          const RadarNumbers(filtered: RadarTri.yes, exitCountry: 'ir'),
        ),
        RadarWeakness.iranExit,
      );
      expect(
        radarWeakness(
          RadarMethodKind.unfilter,
          const RadarNumbers(filtered: RadarTri.yes, exitCountry: 'IR'),
        ),
        isNull,
      );
      expect(
        radarWeakness(
          RadarMethodKind.tunnel,
          const RadarNumbers(filtered: RadarTri.yes, exitCountry: 'IR'),
          requireForeignExit: false,
        ),
        isNull,
      );
    });

    test('stability, latency and speed gates', () {
      expect(
        radarWeakness(
          RadarMethodKind.tunnel,
          const RadarNumbers(stabilityOk: 4, stabilityTotal: 6),
        ),
        RadarWeakness.unstable,
      );
      expect(
        radarWeakness(
          RadarMethodKind.tunnel,
          const RadarNumbers(stabilityOk: 5, stabilityTotal: 6),
        ),
        isNull,
      );
      expect(
        radarWeakness(
          RadarMethodKind.tunnel,
          const RadarNumbers(latencyMs: 3001),
        ),
        RadarWeakness.slowResponse,
      );
      expect(
        radarWeakness(
          RadarMethodKind.tunnel,
          const RadarNumbers(mbps: 0.29),
        ),
        RadarWeakness.slowSpeed,
      );
      expect(
        radarWeakness(
          RadarMethodKind.tunnel,
          const RadarNumbers(mbps: 0.3),
        ),
        isNull,
      );
    });

    test('weakness texts are present for every case', () {
      for (final w in RadarWeakness.values) {
        expect(radarWeaknessText(w).trim(), isNotEmpty);
      }
    });
  });

  group('radarJudgeUdp', () {
    const grounded = [
      RadarUdpProbe('stun.l.google.com', 19302, 2, 0),
      RadarUdpProbe('stun.cloudflare.com', 3478, 2, 0),
      RadarUdpProbe('1.1.1.1', 53, 2, 0),
      RadarUdpProbe('1.1.1.1', 443, 2, 0),
    ];

    test('one valid answer proves UDP open', () {
      final v = radarJudgeUdp([
        ...grounded,
        const RadarUdpProbe('1.1.1.1', 53, 2, 0),
        const RadarUdpProbe('www.google.com', 443, 2, 1),
      ], false);
      expect(v.udp, RadarTri.yes);
      expect(v.why, RadarUdpWhy.answered);
      expect(v.answeredBy, ['www.google.com']);
    });

    test('silence is only "blocked" with enough independent probes', () {
      final v = radarJudgeUdp(grounded, true);
      expect(v.udp, RadarTri.no);
      expect(v.why, RadarUdpWhy.allSilent);
    });

    test('failed TCP leaves the answer unknown', () {
      final v = radarJudgeUdp(grounded, false);
      expect(v.udp, RadarTri.unknown);
      expect(v.why, RadarUdpWhy.tcpDown);
    });

    test('not enough independent probes stays unknown', () {
      final twoHostsOnePort = [
        const RadarUdpProbe('a', 443, 2, 0),
        const RadarUdpProbe('b', 443, 2, 0),
      ];
      expect(radarJudgeUdp(twoHostsOnePort, true).udp, RadarTri.unknown);
      expect(radarJudgeUdp(twoHostsOnePort, true).why, RadarUdpWhy.notEnough);

      final oneTryEach = [
        const RadarUdpProbe('a', 53, 1, 0),
        const RadarUdpProbe('a', 443, 1, 0),
        const RadarUdpProbe('b', 53, 1, 0),
      ];
      expect(radarJudgeUdp(oneTryEach, true).why, RadarUdpWhy.notEnough);

      final oneHostTwoPorts = [
        const RadarUdpProbe('a', 53, 2, 0),
        const RadarUdpProbe('a', 443, 2, 0),
        const RadarUdpProbe('a', 80, 2, 0),
      ];
      expect(radarJudgeUdp(oneHostTwoPorts, true).why, RadarUdpWhy.notEnough);

      final threeHostsOnePort = [
        const RadarUdpProbe('a', 443, 2, 0),
        const RadarUdpProbe('b', 443, 2, 0),
        const RadarUdpProbe('c', 443, 2, 0),
      ];
      expect(radarJudgeUdp(threeHostsOnePort, true).why, RadarUdpWhy.notEnough);
    });
  });
}
