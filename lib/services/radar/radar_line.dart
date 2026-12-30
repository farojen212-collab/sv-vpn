/// «اینترنت شما»: what the phone's own line can do, measured straight over
/// the line (the app's own VPN is paused for the run).
///
/// Light probes only — they run beside the methods' tests — and every item
/// that cannot be established honestly is reported as unknown rather than
/// guessed. Nothing identifying is kept: no address, no Wi-Fi name, nothing a
/// resolver answered.
///
/// Ported from MLM Scout's ScoutLine (Original developer: mlmvpn —
/// https://github.com/mlmvpn, GPL-3.0), adapted to SV VPN's native bridge and
/// probe set.
library;

import 'dart:async';
import 'dart:io';

import '../native_bridge.dart';
import 'radar_models.dart';
import 'radar_net.dart';
import 'socks_relay.dart';

typedef LineUpdate = void Function(LineFacts Function(LineFacts) change);

/// Coarse facts about the active network, straight from Android.
class LineSnapshot {
  const LineSnapshot({
    required this.online,
    required this.vpnActive,
    required this.hasV4,
    required this.hasV6,
    required this.cellular,
    required this.netType,
    required this.operator,
    required this.metered,
    required this.facts,
  });

  final bool online;
  final bool vpnActive;
  final bool hasV4;
  final bool hasV6;
  final bool cellular;
  final String? netType;
  final String? operator;
  final bool? metered;

  /// Initial [LineFacts] (system-known facts; probes fill in the rest).
  final LineFacts facts;

  String get label => radarNetLabel(facts);

  /// Key used to decide which saved runs belong to this network. Deliberately
  /// ignores [vpnActive]: the run itself pauses our VPN, and history must stay
  /// attached to the underlying network.
  String get netKey => [netType ?? '-', operator ?? ''].join('|');
}

void _applyInfo(
  Map<String, dynamic>? info, {
  required void Function(LineSnapshot) done,
}) {
  bool? asBool(Object? v) => v is bool ? v : null;
  String? nonEmpty(Object? v) {
    if (v is! String) return null;
    final s = v.trim();
    return s.isEmpty ? null : s;
  }

  final online = asBool(info?['online']) ?? false;
  final rawType = info?['netType'];
  final netType = switch (rawType) {
    'wifi' || 'cell' || 'ethernet' => rawType as String,
    'other' => 'other',
    _ => null,
  };
  final cell = netType == 'cell';
  final operator = cell ? nonEmpty(info?['operator']) : null;
  final hasV4Flag = asBool(info?['hasV4']);
  final hasV6Flag = asBool(info?['hasV6']);
  final hasV6 = hasV6Flag == true;
  final hasV4 = hasV4Flag == true || hasV4Flag == null && !hasV6;
  final metered = asBool(info?['metered']);
  final facts = LineFacts(
    netType: netType,
    operator: operator,
    metered: metered,
    validated: asBool(info?['validated']),
    captive: asBool(info?['captive']),
    privateDns: asBool(info?['privateDns']),
    v4: hasV4 ? null : FamState.none,
    v6: hasV6 ? null : FamState.none,
  );
  done(
    LineSnapshot(
      online: online,
      vpnActive: asBool(info?['vpnActive']) == true,
      hasV4: hasV4,
      hasV6: hasV6,
      cellular: cell,
      netType: netType,
      operator: operator,
      metered: metered,
      facts: facts,
    ),
  );
}

/// Pure snapshot mapping, so it can be tested without Android.
LineSnapshot radarSnapshotFromInfo(Map<String, dynamic>? info) {
  late LineSnapshot snap;
  _applyInfo(info, done: (s) => snap = s);
  return snap;
}

/// Reads the active network's coarse facts through the native bridge.
Future<LineSnapshot> radarLineSnapshot({
  Future<Map<String, dynamic>?> Function()? networkInfo,
}) async {
  Map<String, dynamic>? info;
  try {
    info = await (networkInfo ?? NativeBridge.networkInfo)();
  } catch (_) {
    info = null;
  }
  return radarSnapshotFromInfo(info);
}

class RadarLine {
  RadarLine({
    required this.snapshot,
    required this.onUpdate,
    this.abort,
  });

  final LineSnapshot snapshot;
  final LineUpdate onUpdate;
  final RadarAbort? abort;

  void _update(LineFacts Function(LineFacts) change) => onUpdate(change);

  /// Everything light, side by side: reach, families, TCP set, UDP/QUIC, DNS,
  /// SNI/name filter and plain HTTP.
  Future<void> run() async {
    await Future.wait<void>([
      _guard(_reach()),
      _guard(_families()),
      _guard(_tcpSet()),
      _guard(_udp()),
      _guard(_dns()),
      _guard(_tlsSni()),
      _guard(_httpPlain()),
    ]);
  }

  Future<void> _guard(Future<void> f) async {
    try {
      await f;
    } on RadarAborted {
      // The run was stopped; its results are discarded by the controller.
    } catch (_) {
      // A failed light probe is simply left as "not measured".
    }
  }

  Future<InternetAddress?> _lookupOne(
    String host, {
    bool v6 = false,
    int timeoutMs = 4000,
  }) async {
    try {
      final type =
          v6 ? InternetAddressType.IPv6 : InternetAddressType.IPv4;
      final list = await InternetAddress.lookup(host, type: type)
          .timeout(Duration(milliseconds: timeoutMs));
      for (final a in list) {
        if (a.type == type) return a;
      }
    } on RadarAborted {
      rethrow;
    } catch (_) {}
    return null;
  }

  // ---- international / domestic, HTTPS, the clock ---------------------------

  Future<void> _reach() async {
    final googleF = radarHttps204(timeoutMs: 6000, abort: abort);
    final cfF = () async {
      final t = await radarTcpTime(
        address: InternetAddress('1.1.1.1'),
        port: 443,
        timeoutMs: 4000,
        abort: abort,
      );
      if (t != null) return t;
      return radarTcpTime(
        address: InternetAddress('8.8.8.8'),
        port: 443,
        timeoutMs: 4000,
        abort: abort,
      );
    }();
    final homeF = () async {
      for (final h in const ['www.aparat.com', 'www.digikala.com']) {
        try {
          final a = await _lookupOne(h);
          if (a == null) continue;
          final t = await radarTlsTime(
            address: a,
            sni: h,
            timeoutMs: 6000,
            verify: false,
            abort: abort,
          );
          if (t != null) return true;
        } on RadarAborted {
          rethrow;
        } catch (_) {}
      }
      return false;
    }();

    final res = await Future.wait<Object?>([googleF, cfF, homeF]);
    final g = res[0] as RadarHit?;
    final c = res[1] as int?;
    final d = res[2] as bool;
    final foreign = g != null || c != null;
    _update(
      (it) => it.copyWith(
        intl: foreign
            ? RadarTri.yes
            : (d ? RadarTri.no : RadarTri.unknown),
        domestic: d
            ? RadarTri.yes
            : (foreign ? RadarTri.no : RadarTri.unknown),
        https: g != null
            ? RadarTri.yes
            : (foreign ? RadarTri.no : RadarTri.unknown),
        clockSkewS: radarClockSkewSeconds(g?.date),
      ),
    );
  }

  // ---- IPv4 / IPv6 -----------------------------------------------------------

  /// Places to knock on for one family: big sites asked of this network's own
  /// resolver (answers that are the filter's block page or private are
  /// dropped), then fixed public addresses.
  Future<List<InternetAddress>> _familyTargets(bool v6) async {
    const names = [
      'www.google.com',
      'www.cloudflare.com',
      'www.wikipedia.org',
      'www.aparat.com',
      'www.digikala.com',
      'www.microsoft.com',
    ];
    final seen = <String>{};
    final out = <InternetAddress>[];
    for (final h in names) {
      try {
        final type =
            v6 ? InternetAddressType.IPv6 : InternetAddressType.IPv4;
        final list = await InternetAddress.lookup(h, type: type)
            .timeout(const Duration(milliseconds: 3000));
        for (final a in list) {
          if (a.type == type && !radarIsBogon(a.address)) {
            if (seen.add(a.address)) out.add(a);
            break;
          }
        }
      } on RadarAborted {
        rethrow;
      } catch (_) {}
    }
    final fixed = v6
        ? const ['2606:4700:4700::1111', '2001:4860:4860::8888', '2620:fe::fe']
        : const ['1.1.1.1', '8.8.8.8', '9.9.9.9'];
    for (final f in fixed) {
      final a = InternetAddress.tryParse(f);
      if (a != null && seen.add(a.address)) out.add(a);
    }
    return out;
  }

  Future<InternetAddress?> _firstAnswering(List<InternetAddress> targets) async {
    for (final a in targets) {
      final t = await radarTcpTime(
        address: a,
        port: 443,
        timeoutMs: 4000,
        abort: abort,
      );
      if (t != null) return a;
    }
    return null;
  }

  Future<void> _families() async {
    final targetsF = Future.wait<List<InternetAddress>>([
      snapshot.hasV4 ? _familyTargets(false) : Future.value(const []),
      snapshot.hasV6 ? _familyTargets(true) : Future.value(const []),
    ]);
    final targets = await targetsF;
    final v4okF = _firstAnswering(targets[0]);
    final v6okF = _firstAnswering(targets[1]);
    final v4ok = await v4okF;
    final v6ok = await v6okF;
    _update(
      (it) => it.copyWith(
        v4: it.v4 == FamState.none
            ? FamState.none
            : (v4ok != null ? FamState.works : FamState.broken),
        v6: it.v6 == FamState.none
            ? FamState.none
            : (v6ok != null ? FamState.works : FamState.broken),
      ),
    );
    // The place that answered on each family, taken in turns so a dip on the
    // line falls on both.
    final a4 = <int>[];
    final a6 = <int>[];
    for (var i = 0; i < 5; i++) {
      if (v4ok != null) {
        final t = await radarTcpTime(
          address: v4ok,
          port: 443,
          timeoutMs: 3000,
          abort: abort,
        );
        if (t != null) a4.add(t);
      }
      if (v6ok != null) {
        final t = await radarTcpTime(
          address: v6ok,
          port: 443,
          timeoutMs: 3000,
          abort: abort,
        );
        if (t != null) a6.add(t);
      }
    }
    _update(
      (it) => it.copyWith(
        v4Ms: radarMedian(a4),
        v6Ms: radarMedian(a6),
      ),
    );
  }

  // ---- TCP and the line's delay ---------------------------------------------

  Future<void> _tcpSet() async {
    const targets = <(String, int)>[
      ('1.1.1.1', 443),
      ('1.1.1.1', 80),
      ('8.8.8.8', 443),
      ('8.8.4.4', 443),
      ('9.9.9.9', 443),
      ('208.67.222.222', 443),
      ('142.250.185.68', 443),
      ('151.101.1.69', 443),
    ];
    final times = await Future.wait<int?>(targets.map(
      (t) => radarTcpTime(
        address: InternetAddress(t.$1),
        port: t.$2,
        timeoutMs: 4000,
        abort: abort,
      ),
    ));
    // To the first place that answered: 1.1.1.1 alone left the line's delay
    // empty wherever the filter drops it.
    final rtt = <int>[];
    final idx = times.indexWhere((t) => t != null);
    if (idx >= 0) {
      final (h, p) = targets[idx];
      for (var i = 0; i < 3; i++) {
        final t = await radarTcpTime(
          address: InternetAddress(h),
          port: p,
          timeoutMs: 3000,
          abort: abort,
        );
        if (t != null) rtt.add(t);
      }
    }
    final answered = times.whereType<int>().toList(growable: false);
    _update(
      (it) => it.copyWith(
        tcpOk: answered.length,
        tcpTotal: targets.length,
        tcpMs: radarMedian(answered),
        rttMs: radarMedian(rtt),
      ),
    );
  }

  // ---- UDP, QUIC -------------------------------------------------------------

  Future<RadarUdpProbe> _udpProbe(
    String target,
    int port,
    Future<bool> Function() once,
  ) async {
    var valid = 0;
    for (var i = 0; i < 2; i++) {
      try {
        if (await once()) valid++;
      } on RadarAborted {
        rethrow;
      } catch (_) {}
    }
    return RadarUdpProbe(target, port, 2, valid);
  }

  Future<void> _udp() async {
    final resolved = await Future.wait<InternetAddress?>([
      _lookupOne('stun.l.google.com'),
      _lookupOne('stun.cloudflare.com'),
      _lookupOne('www.google.com'),
    ]);
    final stunG = resolved[0];
    final stunC = resolved[1];
    final googleWeb = resolved[2];
    // The comparison TCP goes to the same companies the UDP probes go to,
    // several of them: with only 1.1.1.1 and 8.8.8.8, a line that filters those
    // two made every UDP verdict «نمی‌شود گفت».
    final tcpWorksF = () async {
      final list = <InternetAddress?>[
        stunG,
        stunC,
        googleWeb,
        InternetAddress.tryParse('1.1.1.1'),
        InternetAddress.tryParse('8.8.8.8'),
      ];
      for (final a in list.whereType<InternetAddress>()) {
        final t = await radarTcpTime(
          address: a,
          port: 443,
          timeoutMs: 4000,
          abort: abort,
        );
        if (t != null) return true;
      }
      return false;
    }();

    final probeFutures = <Future<RadarUdpProbe>>[
      if (stunG != null)
        _udpProbe(
          'stun.l.google.com',
          19302,
          () => radarStunProbe(stunG, 19302, abort: abort),
        ),
      if (stunC != null)
        _udpProbe(
          'stun.cloudflare.com',
          3478,
          () => radarStunProbe(stunC, 3478, abort: abort),
        ),
      _udpProbe('1.1.1.1', 53, () => radarWhoamiProbe(abort: abort)),
      _udpProbe(
        '1.1.1.1',
        443,
        () => radarQuicProbe(InternetAddress('1.1.1.1'), 443, abort: abort),
      ),
      if (googleWeb != null)
        _udpProbe(
          'www.google.com',
          443,
          () => radarQuicProbe(googleWeb, 443, abort: abort),
        ),
    ];
    final probesF = Future.wait(probeFutures);
    final probes = await probesF;
    final tcpWorks = await tcpWorksF;
    final verdict = radarJudgeUdp(probes, tcpWorks);
    final quicOk = probes.any((p) => p.port == 443 && p.valid > 0);
    final why = switch (verdict.why) {
      RadarUdpWhy.answered =>
        'جواب معتبر از: ${verdict.answeredBy.join('، ')}',
      RadarUdpWhy.allSilent =>
        '${probes.length} کاوش مستقل، هرکدام دو بار، بی‌جواب ماند؛ TCP به همان سرورها کار می‌کند',
      RadarUdpWhy.tcpDown => 'TCP هم کار نکرد؛ نمی‌شود گفت',
      RadarUdpWhy.notEnough => 'شواهد کافی نیست',
    };
    final quic = quicOk
        ? RadarTri.yes
        : (verdict.udp != RadarTri.unknown ? RadarTri.no : RadarTri.unknown);
    _update(
      (it) => it.copyWith(
        udp: verdict.udp,
        udpWhy: why,
        quic: quic,
      ),
    );
  }

  // ---- DNS -------------------------------------------------------------------

  Future<List<String>?> _resolveAddrs(String host) async {
    try {
      final l = await InternetAddress.lookup(host)
          .timeout(const Duration(milliseconds: 5000));
      return l.map((a) => a.address).toList(growable: false);
    } on RadarAborted {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  Future<void> _dns() async {
    final sw = Stopwatch()..start();
    final google = await _resolveAddrs('www.google.com');
    final dnsMs = google != null ? sw.elapsedMilliseconds : null;
    final filtered = await Future.wait<List<String>?>([
      _resolveAddrs('www.youtube.com'),
      _resolveAddrs('www.instagram.com'),
    ]);
    final tampered = filtered.any((l) => l != null && l.any(radarIsBogon))
        ? RadarTri.yes
        : google != null && filtered.any((l) => l == null || l.isEmpty)
            ? RadarTri.yes
            : filtered.every((l) => l != null && l.isNotEmpty)
                ? RadarTri.no
                : RadarTri.unknown;
    var doh = false;
    for (final server in const ['1.1.1.1', '8.8.8.8']) {
      if (doh) break;
      try {
        doh = await radarDohWorks(server: server, abort: abort);
      } on RadarAborted {
        rethrow;
      } catch (_) {
        doh = false;
      }
    }
    _update(
      (it) => it.copyWith(
        dnsMs: dnsMs,
        dnsTampered: tampered,
        doh: doh
            ? RadarTri.yes
            : (google != null ? RadarTri.no : RadarTri.unknown),
      ),
    );
  }

  // ---- TLS and name-based filtering -----------------------------------------

  Future<void> _tlsSni() async {
    final addr = await _lookupOne('www.google.com');
    if (addr == null) {
      _update((it) => it.copyWith(sniFilter: RadarTri.unknown));
      return;
    }
    final open = await radarTlsTime(
      address: addr,
      sni: 'www.google.com',
      timeoutMs: 6000,
      abort: abort,
    );
    // The same free address, asked for a filtered name: only the name differs.
    var filtered = await radarTlsTime(
      address: addr,
      sni: kRadarFilteredHost,
      timeoutMs: 6000,
      abort: abort,
    );
    filtered ??= await radarTlsTime(
      address: addr,
      sni: kRadarFilteredHost,
      timeoutMs: 6000,
      abort: abort,
    );
    _update(
      (it) => it.copyWith(
        tlsMs: open,
        sniFilter: open == null
            ? RadarTri.unknown
            : (filtered == null ? RadarTri.yes : RadarTri.no),
      ),
    );
  }

  Future<void> _httpPlain() async {
    final r = await radarHttpPlain(timeoutMs: 6000, abort: abort);
    _update(
      (it) => it.copyWith(
        http: r != null ? RadarTri.yes : RadarTri.unknown,
        httpTampered: r == null
            ? RadarTri.unknown
            : (r.code == 204 ? RadarTri.no : RadarTri.yes),
      ),
    );
  }

  // ---- the line's own speed sample ------------------------------------------

  /// The line's own speed over the same kind of file every method is sampled
  /// with. Google's own download host refuses Iranian addresses, so the next
  /// sources are tried; null when none gave a usable sample.
  Future<double?> directMbps(int maxBytes) async {
    for (final url in kRadarDirectSpeedUrls) {
      try {
        final s = await radarDownload(
          url: url,
          maxBytes: maxBytes,
          timeoutMs: 20000,
          abort: abort,
        );
        if (s != null) return s.mbps;
      } on RadarAborted {
        rethrow;
      } catch (_) {}
    }
    return null;
  }
}
