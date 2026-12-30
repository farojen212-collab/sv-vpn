/// The Radar's ranking and summary: pure so they can be unit-tested and
/// explained.
///
/// Ported from MLM Scout's ScoutScore/ScoutSummary (Original developer: mlmvpn
/// — https://github.com/mlmvpn, GPL-3.0). Every part is 0..1 relative to the
/// best of the same run and the same kind, as a ratio, and the parts are
/// combined as a weighted geometric mean — one large weakness is not bought
/// back by one large strength. Stability is squared on the way in. A part
/// that was not measured is left out and the remaining weights are scaled back
/// up, so a method is never punished for a round that did not run.
library;

import 'dart:math' as math;

import 'radar_models.dart';

const Map<String, double> kRadarScoreWeights = {
  'latency': 0.30,
  'speed': 0.25,
  'stability': 0.30,
  'connect': 0.10,
  'family': 0.05,
};

/// Working on this network in earlier runs too: at most this much on top,
/// never past 100.
const double kRadarTrustMax = 0.03;

class RadarScoreInput {
  const RadarScoreInput({
    required this.id,
    this.latencyMs,
    this.mbps,
    this.stability,
    this.connectMs,
    this.famFit,
    this.historyOk = 0,
    this.historyRuns = 0,
  });

  final String id;
  final int? latencyMs;
  final double? mbps;

  /// Share of the stability attempts that succeeded, 0..1.
  final double? stability;
  final int? connectMs;

  /// 1.0 when it works on every IP family the line has; less when only on
  /// one of two.
  final double? famFit;
  final int historyOk;
  final int historyRuns;
}

class RadarScoreResult {
  const RadarScoreResult(this.id, this.total, this.parts);

  final String id;
  final double total;
  final Map<String, double> parts;
}

double _clamp(double v) {
  if (v.isNaN) return 0.01;
  return v.clamp(0.01, 1.0).toDouble();
}

List<RadarScoreResult> radarScore(List<RadarScoreInput> inputs) {
  if (inputs.isEmpty) return const [];
  int? bestLat;
  double? bestSpeed;
  double? bestStab;
  int? bestConn;
  for (final i in inputs) {
    final lat = i.latencyMs;
    if (lat != null && lat > 0 && (bestLat == null || lat < bestLat)) {
      bestLat = lat;
    }
    final sp = i.mbps;
    if (sp != null && sp > 0 && (bestSpeed == null || sp > bestSpeed)) {
      bestSpeed = sp;
    }
    final st = i.stability;
    if (st != null && st > 0 && (bestStab == null || st > bestStab)) {
      bestStab = st;
    }
    final cn = i.connectMs;
    if (cn != null && cn > 0 && (bestConn == null || cn < bestConn)) {
      bestConn = cn;
    }
  }

  final results = <({int index, RadarScoreResult result})>[];
  for (var index = 0; index < inputs.length; index++) {
    final i = inputs[index];
    final parts = <String, double>{};
    if (bestLat != null && i.latencyMs != null) {
      parts['latency'] = _clamp(bestLat / math.max(i.latencyMs!, 1));
    }
    if (bestSpeed != null && i.mbps != null) {
      parts['speed'] = _clamp(i.mbps! / bestSpeed);
    }
    if (bestStab != null && i.stability != null) {
      final ratio = i.stability! / bestStab;
      parts['stability'] = _clamp(ratio * ratio);
    }
    if (bestConn != null && i.connectMs != null) {
      parts['connect'] = _clamp(bestConn / math.max(i.connectMs!, 1));
    }
    if (i.famFit != null) {
      parts['family'] = _clamp(i.famFit!);
    }
    var wSum = 0.0;
    var logSum = 0.0;
    for (final e in parts.entries) {
      final w = kRadarScoreWeights[e.key] ?? 0.0;
      wSum += w;
      logSum += w * math.log(e.value);
    }
    final gm = wSum <= 0 ? 0.0 : math.exp(logSum / wSum);
    final trust = i.historyRuns > 0
        ? kRadarTrustMax * i.historyOk / i.historyRuns
        : 0.0;
    final total = 100.0 * math.min(1.0, gm * (1 + trust));
    results.add((
      index: index,
      result: RadarScoreResult(i.id, total, parts),
    ));
  }
  results.sort((a, b) {
    final c = b.result.total.compareTo(a.result.total);
    if (c != 0) return c;
    final la = inputs[a.index].latencyMs ?? (1 << 62);
    final lb = inputs[b.index].latencyMs ?? (1 << 62);
    final l = la.compareTo(lb);
    if (l != 0) return l;
    return a.index.compareTo(b.index);
  });
  return results.map((e) => e.result).toList(growable: false);
}

class RadarSummaryData {
  const RadarSummaryData({
    this.best,
    this.fastest,
    this.lowestLatency,
    this.mostStable,
    this.otherHealthy = const [],
    this.unfilterBest,
    this.antisanctionBest,
    this.failed = const [],
    this.setup = const [],
    this.upcoming = const [],
    this.other = const [],
    this.scores = const {},
  });

  /// «بهترین انتخاب برای اینترنت شما»: a full tunnel with real data, never a
  /// weak one.
  final String? best;
  final String? fastest;
  final String? lowestLatency;
  final String? mostStable;

  /// Healthy methods other than the ones named above, best first.
  final List<String> otherHealthy;

  /// The fastest way to open filtered sites WITHOUT changing the address.
  final String? unfilterBest;
  final String? antisanctionBest;
  final List<String> failed;
  final List<String> setup;
  final List<String> upcoming;

  /// Cancelled, inconclusive, service down, not for this line.
  final List<String> other;
  final Map<String, double> scores;
}

RadarStatus? _famStatus(RadarMethodResult m, RadarFam fam) {
  RadarStatus? best;
  for (final v in m.variants) {
    if (v.fam != fam) continue;
    if (best == null || radarRank(v.status) < radarRank(best)) {
      best = v.status;
    }
  }
  return best;
}

double? _famFit(RadarMethodResult m, bool lineV4, bool lineV6) {
  final hasMarked = m.variants.any((v) => v.fam != RadarFam.auto);
  if (!(lineV4 && lineV6)) return hasMarked ? 1.0 : null;
  if (!hasMarked) return null;
  final v4 = _famStatus(m, RadarFam.v4)?.healthy == true;
  final v6 = _famStatus(m, RadarFam.v6)?.healthy == true;
  if (v4 && v6) return 1.0;
  if (v4 || v6) return 0.85;
  return null;
}

RadarScoreInput radarSummaryInput(
  RadarMethodResult m,
  bool lineV4,
  bool lineV6,
  ({int ok, int runs})? history,
) {
  final n = m.best?.numbers ?? const RadarNumbers();
  return RadarScoreInput(
    id: m.id,
    latencyMs: n.latencyMs,
    mbps: n.mbps,
    stability: n.stabilityRate,
    connectMs: n.connectMs,
    famFit: _famFit(m, lineV4, lineV6),
    historyOk: history?.ok ?? 0,
    historyRuns: history?.runs ?? 0,
  );
}

RadarSummaryData radarBuildSummary({
  required Iterable<RadarMethodResult> methods,
  required RadarMethodInfo? Function(String id) info,
  required bool lineV4,
  required bool lineV6,
  Map<String, ({int ok, int runs})> history = const {},
}) {
  final list = methods.toList(growable: false);
  RadarMethodKind? kindOf(RadarMethodResult m) => info(m.id)?.kind;
  final data = list
      .where((m) => info(m.id)?.evidence == RadarEvidence.data)
      .toList(growable: false);
  final scores = <String, double>{};

  List<String> rank(List<RadarMethodResult> l) {
    final r = radarScore(
      l
          .map((m) => radarSummaryInput(m, lineV4, lineV6, history[m.id]))
          .toList(growable: false),
    );
    for (final s in r) {
      scores[s.id] = s.total;
    }
    return r.map((s) => s.id).toList(growable: false);
  }

  final tunnels = data
      .where((m) => kindOf(m) == RadarMethodKind.tunnel && m.status.healthy)
      .toList(growable: false);
  final tunnelOrder = rank(tunnels);
  final worksIds = tunnels
      .where((m) => m.status == RadarStatus.works)
      .map((m) => m.id)
      .toSet();
  String? best;
  for (final id in tunnelOrder) {
    if (worksIds.contains(id)) {
      best = id;
      break;
    }
  }

  String? pick(num? Function(RadarNumbers n) by, {required bool max}) {
    final measured = <(String, num)>[];
    for (final m in tunnels) {
      final nums = m.best?.numbers;
      if (nums == null) continue;
      final v = by(nums);
      if (v != null) measured.add((m.id, v));
    }
    if (measured.length < 2) return null;
    var bestId = measured.first.$1;
    var bestVal = measured.first.$2;
    for (final e in measured.skip(1)) {
      final better = max ? e.$2 > bestVal : e.$2 < bestVal;
      if (better) {
        bestId = e.$1;
        bestVal = e.$2;
      }
    }
    return bestId;
  }

  final fastest = pick((n) => n.mbps, max: true);
  final lowest = pick((n) => n.latencyMs, max: false);
  String? stable;
  final stableList = <(RadarMethodResult, RadarNumbers)>[];
  for (final m in tunnels) {
    final n = m.best?.numbers;
    if (n != null && n.stabilityRate != null) stableList.add((m, n));
  }
  if (stableList.length >= 2) {
    stableList.sort((a, b) {
      final c = b.$2.stabilityRate!.compareTo(a.$2.stabilityRate!);
      if (c != 0) return c;
      final ja = a.$2.jitterMs ?? (1 << 62);
      final jb = b.$2.jitterMs ?? (1 << 62);
      return ja.compareTo(jb);
    });
    stable = stableList.first.$1.id;
  }

  final unfilter = data
      .where(
        (m) =>
            kindOf(m) == RadarMethodKind.unfilter &&
            m.status == RadarStatus.works,
      )
      .toList(growable: false);
  final unfilterOrder = rank(unfilter);
  final unfilterBest = unfilterOrder.isEmpty ? null : unfilterOrder.first;
  final sanction = data
      .where(
        (m) =>
            kindOf(m) == RadarMethodKind.antisanction &&
            m.status == RadarStatus.works,
      )
      .toList(growable: false);
  final sanctionOrder = rank(sanction);
  final antisanctionBest = sanctionOrder.isEmpty ? null : sanctionOrder.first;

  // The rest of the healthy ones, including handshake-only methods, scored
  // inside their kind.
  rank(
    list
        .where((m) => m.status.healthy && !scores.containsKey(m.id))
        .toList(growable: false),
  );

  final named = <String>{
    ?best,
    ?unfilterBest,
    ?antisanctionBest,
  };
  final otherHealthy = list
      .where((m) => m.status.healthy && !named.contains(m.id))
      .toList()
    ..sort((a, b) {
      final c = radarRank(a.status).compareTo(radarRank(b.status));
      if (c != 0) return c;
      return (scores[b.id] ?? 0.0).compareTo(scores[a.id] ?? 0.0);
    });

  List<String> idsWhere(bool Function(RadarStatus) test) => list
      .where((m) => test(m.status))
      .map((m) => m.id)
      .toList(growable: false);

  return RadarSummaryData(
    best: best,
    fastest: fastest,
    lowestLatency: lowest,
    mostStable: stable,
    otherHealthy: otherHealthy.map((m) => m.id).toList(growable: false),
    unfilterBest: unfilterBest,
    antisanctionBest: antisanctionBest,
    failed: idsWhere((s) => s == RadarStatus.failed),
    setup: idsWhere(
      (s) =>
          s == RadarStatus.needsSetup ||
          s == RadarStatus.notInstalled ||
          s == RadarStatus.onDemand,
    ),
    upcoming: idsWhere((s) => s == RadarStatus.upcoming),
    other: idsWhere(
      (s) =>
          s == RadarStatus.cancelled ||
          s == RadarStatus.inconclusive ||
          s == RadarStatus.serviceDown ||
          s == RadarStatus.notApplicable,
    ),
    scores: scores,
  );
}
