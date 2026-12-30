import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:takvpn/services/radar/radar_models.dart';
import 'package:takvpn/services/radar/radar_score.dart';

RadarVariantResult _variant(
  String id,
  RadarStatus status, {
  RadarNumbers numbers = const RadarNumbers(),
  RadarFam fam = RadarFam.auto,
}) =>
    RadarVariantResult(
      id: id,
      label: id,
      fam: fam,
      status: status,
      numbers: numbers,
      at: 1,
    );

RadarMethodResult _method(
  String id,
  RadarStatus status, {
  RadarNumbers numbers = const RadarNumbers(),
  List<RadarVariantResult>? variants,
  String? reason,
}) =>
    RadarMethodResult(
      id: id,
      status: status,
      reason: reason,
      variants: variants ??
          (status == RadarStatus.works ||
                  status == RadarStatus.weak ||
                  status == RadarStatus.failed
              ? [_variant(id, status, numbers: numbers)]
              : const []),
      updatedAt: 1,
    );

void main() {
  group('radarScore', () {
    test('a single measured part is relative to the best of the run', () {
      final out = radarScore(const [
        RadarScoreInput(id: 'a', latencyMs: 100),
        RadarScoreInput(id: 'b', latencyMs: 200),
      ]);
      expect(out.map((r) => r.id).toList(), ['a', 'b']);
      expect(out[0].total, closeTo(100, 1e-9));
      expect(out[0].parts.keys, ['latency']);
      expect(out[1].total, closeTo(50, 1e-9));
      expect(out[1].parts.keys, ['latency']);
    });

    test('weighted geometric mean: weights are not bought back', () {
      const a = RadarScoreInput(id: 'a', latencyMs: 100, mbps: 5);
      const b = RadarScoreInput(id: 'b', latencyMs: 200, mbps: 10);
      final out = radarScore(const [a, b]);
      final expectedA = 100 * math.pow(0.5, 5 / 11);
      final expectedB = 100 * math.pow(0.5, 6 / 11);
      expect(out.map((r) => r.id).toList(), ['a', 'b']);
      expect(out[0].parts['latency'], 1.0);
      expect(out[0].parts['speed'], 0.5);
      expect(out[1].parts['latency'], 0.5);
      expect(out[1].parts['speed'], 1.0);
      expect(out[0].total, closeTo(expectedA, 1e-9));
      expect(out[1].total, closeTo(expectedB, 1e-9));
      // Latency is weighted more than speed (0.30 vs 0.25), so the
      // lower-latency method wins even though the other is twice as fast.
      expect(out[0].total, greaterThan(out[1].total));
    });

    test('stability is squared on the way in', () {
      final out = radarScore(const [
        RadarScoreInput(id: 'steady', stability: 1.0),
        RadarScoreInput(id: 'shaky', stability: 0.8),
      ]);
      expect(out[0].total, closeTo(100, 1e-9));
      expect(out[1].parts['stability'], closeTo(0.64, 1e-9));
      expect(out[1].total, closeTo(64, 1e-9));
    });

    test('unmeasured parts are left out, not scored as zero', () {
      final out = radarScore(const [
        RadarScoreInput(id: 'latOnly', latencyMs: 100),
        RadarScoreInput(id: 'both', latencyMs: 200, mbps: 10),
      ]);
      final latOnly = out.firstWhere((r) => r.id == 'latOnly');
      final both = out.firstWhere((r) => r.id == 'both');
      expect(latOnly.parts.containsKey('speed'), isFalse);
      expect(latOnly.total, closeTo(100, 1e-9));
      expect(both.parts['latency'], 0.5);
      expect(both.parts['speed'], 1.0);
      expect(
        both.total,
        closeTo(100 * math.pow(0.5, 6 / 11), 1e-9),
      );
    });

    test('a method with nothing measured scores zero and sorts last', () {
      final out = radarScore(const [
        RadarScoreInput(id: 'nothing'),
        RadarScoreInput(id: 'measured', latencyMs: 120),
      ]);
      expect(out.map((r) => r.id).toList(), ['measured', 'nothing']);
      expect(out[1].total, 0);
      expect(out[1].parts, isEmpty);
    });

    test('family fit is its own part and tiny ratios clamp to 0.01', () {
      final fam = radarScore(const [
        RadarScoreInput(id: 'full', famFit: 1.0),
        RadarScoreInput(id: 'half', famFit: 0.5),
        RadarScoreInput(id: 'mixed', famFit: 0.85),
      ]);
      Map<String, double> totals(List<RadarScoreResult> l) => {
            for (final r in l) r.id: r.total,
          };
      expect(totals(fam)['full'], closeTo(100, 1e-9));
      expect(totals(fam)['half'], closeTo(50, 1e-9));
      expect(totals(fam)['mixed'], closeTo(85, 1e-9));

      final extreme = radarScore(const [
        RadarScoreInput(id: 'fast', latencyMs: 10),
        RadarScoreInput(id: 'slow', latencyMs: 100000000),
      ]);
      final slow = extreme.firstWhere((r) => r.id == 'slow');
      expect(slow.parts['latency'], 0.01);
      expect(slow.total, closeTo(1.0, 1e-9));
    });

    test('earlier success on the same network adds at most 3 percent', () {
      final plain = radarScore(const [
        RadarScoreInput(id: 'best', latencyMs: 100),
        RadarScoreInput(id: 'second', latencyMs: 200),
      ]);
      expect(plain[1].total, closeTo(50, 1e-9));

      final trusted = radarScore(const [
        RadarScoreInput(id: 'best', latencyMs: 100),
        RadarScoreInput(
          id: 'second',
          latencyMs: 200,
          historyOk: 3,
          historyRuns: 5,
        ),
        RadarScoreInput(id: 'allOk', latencyMs: 200, historyOk: 5, historyRuns: 5),
      ]);
      double totalOf(List<RadarScoreResult> l, String id) =>
          l.firstWhere((r) => r.id == id).total;
      expect(totalOf(trusted, 'second'), closeTo(50 * 1.018, 1e-9));
      expect(totalOf(trusted, 'allOk'), closeTo(51.5, 1e-9));
      // Trust never pushes a score above 100 (capped, not inflated).
      final capped = radarScore(const [
        RadarScoreInput(id: 'top', latencyMs: 100, historyOk: 5, historyRuns: 5),
        RadarScoreInput(id: 'low', latencyMs: 200),
      ]);
      expect(capped.first.id, 'top');
      expect(capped.first.total, 100);
    });

    test('tie breaks keep input order; empty input gives empty output', () {
      expect(radarScore(const []), isEmpty);
      final out = radarScore(const [
        RadarScoreInput(id: 'first', mbps: 10),
        RadarScoreInput(id: 'second', mbps: 10),
      ]);
      expect(out.map((r) => r.id).toList(), ['first', 'second']);
      expect(out[0].total, 100);
      expect(out[1].total, 100);
    });

    test('connect time and mixed parts use all weights', () {
      final out = radarScore(const [
        RadarScoreInput(
          id: 'all',
          latencyMs: 100,
          mbps: 10,
          stability: 1.0,
          connectMs: 1000,
          famFit: 1.0,
        ),
        RadarScoreInput(
          id: 'worst',
          latencyMs: 500,
          mbps: 2,
          stability: 0.5,
          connectMs: 5000,
          famFit: 0.5,
        ),
      ]);
      expect(out.first.id, 'all');
      expect(out.first.total, 100);
      final w = out.last;
      expect(w.parts.keys.toSet(), {'latency', 'speed', 'stability', 'connect', 'family'});
      final wSum = kRadarScoreWeights.values.fold<double>(0, (a, b) => a + b);
      final logSum = kRadarScoreWeights['latency']! * math.log(0.2) +
          kRadarScoreWeights['speed']! * math.log(0.2) +
          kRadarScoreWeights['stability']! * math.log(0.25) +
          kRadarScoreWeights['connect']! * math.log(0.2) +
          kRadarScoreWeights['family']! * math.log(0.5);
      expect(w.total, closeTo(100 * math.exp(logSum / wSum), 1e-9));
    });
  });

  group('radarSummaryInput', () {
    test('family fit is only scored when the line has both families', () {
      final both = _method(
        'warp',
        RadarStatus.works,
        variants: [
          _variant('v4', RadarStatus.works, fam: RadarFam.v4),
          _variant('v6', RadarStatus.works, fam: RadarFam.v6),
        ],
      );
      expect(radarSummaryInput(both, true, true, null).famFit, 1.0);

      final oneOnly = _method(
        'warp',
        RadarStatus.works,
        variants: [
          _variant('v4', RadarStatus.works, fam: RadarFam.v4),
          _variant('v6', RadarStatus.failed, fam: RadarFam.v6),
        ],
      );
      expect(radarSummaryInput(oneOnly, true, true, null).famFit, 0.85);

      final noneHealthy = _method(
        'warp',
        RadarStatus.failed,
        variants: [
          _variant('v4', RadarStatus.failed, fam: RadarFam.v4),
          _variant('v6', RadarStatus.failed, fam: RadarFam.v6),
        ],
      );
      expect(radarSummaryInput(noneHealthy, true, true, null).famFit, isNull);

      // Single-family line: marked variants are 1.0, auto-only has no family part.
      expect(radarSummaryInput(both, true, false, null).famFit, 1.0);
      final auto = _method('warp', RadarStatus.works);
      expect(radarSummaryInput(auto, true, true, null).famFit, isNull);
      expect(radarSummaryInput(auto, true, false, null).famFit, isNull);
    });

    test('numbers and history are passed through', () {
      final m = _method(
        'warp',
        RadarStatus.works,
        numbers: const RadarNumbers(
          latencyMs: 120,
          mbps: 8.5,
          stabilityOk: 5,
          stabilityTotal: 6,
          connectMs: 900,
        ),
      );
      final input = radarSummaryInput(m, true, false, (ok: 2, runs: 3));
      expect(input.id, 'warp');
      expect(input.latencyMs, 120);
      expect(input.mbps, 8.5);
      expect(input.stability, closeTo(5 / 6, 1e-9));
      expect(input.connectMs, 900);
      expect(input.historyOk, 2);
      expect(input.historyRuns, 3);
    });
  });

  group('radarBuildSummary', () {
    test('best needs a full working tunnel, not merely a weak or faster one', () {
      final methods = [
        _method(
          'warp',
          RadarStatus.works,
          numbers: const RadarNumbers(
            latencyMs: 200,
            latencyP95Ms: 240,
            stabilityOk: 6,
            stabilityTotal: 6,
            mbps: 5,
            filtered: RadarTri.yes,
            exitCountry: 'DE',
          ),
        ),
        _method(
          'psiphon',
          RadarStatus.weak,
          numbers: const RadarNumbers(
            latencyMs: 100,
            latencyP95Ms: 160,
            stabilityOk: 6,
            stabilityTotal: 6,
            mbps: 20,
            exitCountry: 'NL',
          ),
          reason: 'سرعت خیلی کم است',
        ),
        _method('openvpn', RadarStatus.failed, reason: 'وصل نشد'),
      ];
      final s = radarBuildSummary(
        methods: methods,
        info: radarMethodInfo,
        lineV4: true,
        lineV6: false,
      );
      expect(s.best, 'warp');
      expect(s.fastest, 'psiphon');
      expect(s.lowestLatency, 'psiphon');
      // Both are perfectly stable; lower jitter (warp: 40 ms) wins the tie.
      expect(s.mostStable, 'warp');
      expect(s.otherHealthy, ['psiphon']);
      expect(s.failed, ['openvpn']);
      expect(s.scores.keys, containsAll(['warp', 'psiphon']));
      // Scores are relative to every healthy tunnel of the same kind, so the
      // weak-but-faster psiphon scores higher; "best" still prefers a working
      // tunnel over a weak one (same rule as MLM Scout).
      expect(s.scores['psiphon'], 100);
      expect(s.scores['warp'], closeTo(52.0808, 1e-3));
    });

    test('comparative picks need at least two measured tunnels', () {
      final s = radarBuildSummary(
        methods: [
          _method(
            'warp',
            RadarStatus.works,
            numbers: const RadarNumbers(
              latencyMs: 180,
              stabilityOk: 6,
              stabilityTotal: 6,
              mbps: 7,
            ),
          ),
        ],
        info: radarMethodInfo,
        lineV4: true,
        lineV6: false,
      );
      expect(s.best, 'warp');
      expect(s.fastest, isNull);
      expect(s.lowestLatency, isNull);
      expect(s.mostStable, isNull);
      expect(s.otherHealthy, isEmpty);
    });

    test('weak tunnels are never "best" but still get picks', () {
      final s = radarBuildSummary(
        methods: [
          _method(
            'warp',
            RadarStatus.weak,
            numbers: const RadarNumbers(
              latencyMs: 900,
              latencyP95Ms: 1500,
              stabilityOk: 3,
              stabilityTotal: 6,
              mbps: 1,
            ),
            reason: 'خیلی کند جواب می‌دهد',
          ),
          _method(
            'tor',
            RadarStatus.weak,
            numbers: const RadarNumbers(
              latencyMs: 800,
              latencyP95Ms: 1000,
              stabilityOk: 4,
              stabilityTotal: 6,
              mbps: 2,
            ),
            reason: 'ناپایدار',
          ),
        ],
        info: radarMethodInfo,
        lineV4: true,
        lineV6: false,
      );
      expect(s.best, isNull);
      expect(s.fastest, 'tor');
      expect(s.lowestLatency, 'tor');
      expect(s.mostStable, 'tor');
      expect(s.otherHealthy.toSet(), {'warp', 'tor'});
    });

    test('not-working, setup and other states are kept apart', () {
      final s = radarBuildSummary(
        methods: [
          _method('warp', RadarStatus.works, numbers: const RadarNumbers(latencyMs: 200)),
          _method('psiphon', RadarStatus.needsSetup, reason: 'نیاز به حساب'),
          _method('singbox', RadarStatus.notInstalled),
          _method('openvpn', RadarStatus.onDemand),
          _method('urnetwork', RadarStatus.upcoming),
          _method('lantern', RadarStatus.serviceDown),
          _method('geph', RadarStatus.notApplicable),
          _method('tor', RadarStatus.inconclusive),
        ],
        info: radarMethodInfo,
        lineV4: true,
        lineV6: false,
      );
      expect(s.best, 'warp');
      expect(s.failed, isEmpty);
      expect(s.setup, ['psiphon', 'singbox', 'openvpn']);
      expect(s.upcoming, ['urnetwork']);
      expect(s.other, ['lantern', 'geph', 'tor']);
      expect(s.otherHealthy, isEmpty);
    });

    test('failed is separate from setup', () {
      final s = radarBuildSummary(
        methods: [
          _method('warp', RadarStatus.failed, reason: 'وصل نشد'),
          _method('psiphon', RadarStatus.cancelled),
          _method('tor', RadarStatus.failed, reason: 'وصل نشد'),
        ],
        info: radarMethodInfo,
        lineV4: true,
        lineV6: false,
      );
      expect(s.best, isNull);
      expect(s.failed, ['warp', 'tor']);
      expect(s.other, ['psiphon']);
      expect(s.otherHealthy, isEmpty);
      expect(s.scores, isEmpty);
    });

    test('kinds are ranked separately; unfilter and antisanction picks', () {
      RadarMethodInfo? customInfo(String id) => switch (id) {
            'warp' => radarMethodInfo('warp'),
            'unf1' => const RadarMethodInfo(
                id: 'unf1',
                title: 'Unfilter 1',
                kind: RadarMethodKind.unfilter,
              ),
            'unf2' => const RadarMethodInfo(
                id: 'unf2',
                title: 'Unfilter 2',
                kind: RadarMethodKind.unfilter,
              ),
            'san1' => const RadarMethodInfo(
                id: 'san1',
                title: 'Sanction 1',
                kind: RadarMethodKind.antisanction,
              ),
            'san2' => const RadarMethodInfo(
                id: 'san2',
                title: 'Sanction 2',
                kind: RadarMethodKind.antisanction,
              ),
            'hs' => const RadarMethodInfo(
                id: 'hs',
                title: 'Handshake tunnel',
                kind: RadarMethodKind.tunnel,
                evidence: RadarEvidence.handshake,
              ),
            _ => null,
          };

      final methods = [
        _method('warp', RadarStatus.works, numbers: const RadarNumbers(latencyMs: 300)),
        _method('unf1', RadarStatus.works, numbers: const RadarNumbers(latencyMs: 100)),
        _method(
          'unf2',
          RadarStatus.weak,
          numbers: const RadarNumbers(latencyMs: 50),
          reason: 'ضعیف',
        ),
        _method('san1', RadarStatus.works, numbers: const RadarNumbers(latencyMs: 150)),
        _method('san2', RadarStatus.failed, reason: 'بسته'),
        _method('hs', RadarStatus.works),
      ];
      final s = radarBuildSummary(
        methods: methods,
        info: customInfo,
        lineV4: true,
        lineV6: false,
      );
      // The best tunnel only considers tunnels; unfilter/antisanction have
      // their own best.
      expect(s.best, 'warp');
      expect(s.unfilterBest, 'unf1');
      expect(s.antisanctionBest, 'san1');
      expect(s.failed, ['san2']);
      // Handshake-only evidence is never ranked as a working data tunnel.
      expect(s.otherHealthy.toSet(), {'hs', 'unf2'});
      // Works come before weak in the remaining healthy list.
      expect(s.otherHealthy.first, 'hs');
      expect(s.scores.keys, containsAll(['warp', 'unf1', 'san1', 'hs', 'unf2']));
      // Only one data tunnel is healthy, so comparative picks stay unmeasured.
      expect(s.fastest, isNull);
      expect(s.lowestLatency, isNull);
      expect(s.mostStable, isNull);
    });

    test('scores feed ranking and history trust is capped', () {
      final s = radarBuildSummary(
        methods: [
          _method('warp', RadarStatus.works, numbers: const RadarNumbers(latencyMs: 100)),
          _method('psiphon', RadarStatus.works, numbers: const RadarNumbers(latencyMs: 200)),
        ],
        info: radarMethodInfo,
        lineV4: true,
        lineV6: false,
        history: const {
          'psiphon': (ok: 3, runs: 5),
          'warp': (ok: 5, runs: 5),
        },
      );
      expect(s.best, 'warp');
      expect(s.scores['warp'], 100);
      expect(s.scores['psiphon'], closeTo(50 * 1.018, 1e-9));
      expect(s.otherHealthy, ['psiphon']);
    });

    test('remaining healthy methods are sorted by score, works before weak', () {
      final s = radarBuildSummary(
        methods: [
          _method(
            'warp',
            RadarStatus.works,
            numbers: const RadarNumbers(latencyMs: 300, mbps: 1),
          ),
          _method(
            'psiphon',
            RadarStatus.works,
            numbers: const RadarNumbers(latencyMs: 200, mbps: 10),
          ),
          _method(
            'singbox',
            RadarStatus.works,
            numbers: const RadarNumbers(latencyMs: 100, mbps: 5),
          ),
          _method(
            'tor',
            RadarStatus.weak,
            numbers: const RadarNumbers(latencyMs: 50, mbps: 50),
            reason: 'ضعیف',
          ),
        ],
        info: radarMethodInfo,
        lineV4: true,
        lineV6: false,
      );
      expect(s.best, isNotNull);
      final rest = s.otherHealthy;
      expect(rest, hasLength(3));
      // The weak method is last even though its raw numbers look best.
      expect(rest.last, 'tor');
      // Among the works, the higher score comes first.
      expect(rest.take(2), containsAll(['psiphon', 'warp']));
      expect(s.scores[rest[0]]!, greaterThanOrEqualTo(s.scores[rest[1]]!));
      expect(rest, isNot(contains(s.best)));
    });
  });
}
