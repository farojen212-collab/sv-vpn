/// Vocabulary of SV VPN's Internet Radar: «on my internet, which of the app's
/// ways really work, and which is best?».
///
/// The model mirrors MLM Scout's honest rules (Original developer: mlmvpn —
/// https://github.com/mlmvpn): a null number means "not measured", never zero;
/// an inconclusive answer is a real answer; nothing identifying (IP address,
/// Wi-Fi name, resolver answer) is stored.
library;

/// Where one method (or one variant of it) stands.
enum RadarStatus {
  waiting,
  checking,

  /// Real data went through it, and it held.
  works,

  /// It carried data, but slowly, unsteadily, or the filtered site did not open.
  weak,
  failed,

  /// Needs an account, a config or a panel first — never "broken".
  needsSetup,

  /// Its engine is not available on this device / build.
  notInstalled,

  /// The service behind it did not answer — not the line's fault.
  serviceDown,

  /// Not for this line / not available for this CPU architecture.
  notApplicable,

  /// Costly to test; only with the user's say-so.
  onDemand,
  cancelled,

  /// The test itself did not finish.
  inconclusive,
  upcoming;

  bool get finished => this != waiting && this != checking;
  bool get healthy => this == works || this == weak;

  static RadarStatus parse(String? value) {
    for (final s in RadarStatus.values) {
      if (s.name == value) return s;
    }
    return RadarStatus.inconclusive;
  }
}

/// How far the proof goes: real data through the method, or only a handshake.
enum RadarEvidence { data, handshake }

/// Kinds are never ranked against each other in the summary.
enum RadarMethodKind { tunnel, unfilter, antisanction }

enum RadarFam {
  v4('IPv4'),
  v6('IPv6'),
  auto('');

  const RadarFam(this.label);
  final String label;

  static RadarFam parse(String? value) {
    for (final f in RadarFam.values) {
      if (f.name == value) return f;
    }
    return RadarFam.auto;
  }
}

/// The live step of a method under test.
enum RadarStep {
  preparing,
  connecting,
  measuring;

  static RadarStep? parse(String? value) {
    for (final s in RadarStep.values) {
      if (s.name == value) return s;
    }
    return null;
  }
}

enum RadarTri {
  yes,
  no,
  unknown;

  static RadarTri? parse(String? value) {
    for (final t in RadarTri.values) {
      if (t.name == value) return t;
    }
    return null;
  }
}

enum FamState {
  none,
  broken,
  works;

  static FamState? parse(String? value) {
    for (final f in FamState.values) {
      if (f.name == value) return f;
    }
    return null;
  }
}

/// One measured variant's numbers. Null means "not measured", never "zero".
class RadarNumbers {
  const RadarNumbers({
    this.connectMs,
    this.latencyMs,
    this.latencyP95Ms,
    this.stabilityOk,
    this.stabilityTotal,
    this.mbps,
    this.speedBytes,
    this.speedApprox = false,
    this.filtered = RadarTri.unknown,
    this.exitCountry,
    this.speedAttempted = false,
  });

  /// From starting the engine to the first verified data.
  final int? connectMs;

  /// Median of small HTTPS requests through the method. Not ICMP.
  final int? latencyMs;
  final int? latencyP95Ms;
  final int? stabilityOk;
  final int? stabilityTotal;

  /// A short throughput sample (1 MB, 512 KB on mobile data), never a full test.
  final double? mbps;
  final int? speedBytes;
  final bool speedApprox;

  /// A filtered site (YouTube) opened through it.
  final RadarTri filtered;

  /// Where it comes out, as a two-letter code, asked through the method itself.
  final String? exitCountry;
  final bool speedAttempted;

  int? get jitterMs => (latencyMs != null && latencyP95Ms != null)
      ? (latencyP95Ms! - latencyMs!).clamp(0, 1 << 30)
      : null;

  double? get stabilityRate {
    final ok = stabilityOk;
    final total = stabilityTotal;
    if (ok == null || total == null || total <= 0) return null;
    return ok / total;
  }

  Map<String, dynamic> toJson() => {
        if (connectMs != null) 'c': connectMs,
        if (latencyMs != null) 'l': latencyMs,
        if (latencyP95Ms != null) 'l95': latencyP95Ms,
        if (stabilityOk != null) 'so': stabilityOk,
        if (stabilityTotal != null) 'st': stabilityTotal,
        if (mbps != null) 'm': mbps,
        if (speedBytes != null) 'sb': speedBytes,
        if (speedApprox) 'sa': true,
        if (speedAttempted) 'sd': true,
        'f': filtered.name,
        if (exitCountry != null) 'x': exitCountry,
      };

  factory RadarNumbers.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const RadarNumbers();
    int? asInt(Object? v) => (v is num) ? v.toInt() : null;
    double? asDouble(Object? v) => (v is num && !v.isNaN) ? v.toDouble() : null;
    return RadarNumbers(
      connectMs: asInt(json['c']),
      latencyMs: asInt(json['l']),
      latencyP95Ms: asInt(json['l95']),
      stabilityOk: asInt(json['so']),
      stabilityTotal: asInt(json['st']),
      mbps: asDouble(json['m']),
      speedBytes: asInt(json['sb']),
      speedApprox: json['sa'] == true,
      filtered: RadarTri.parse(json['f'] as String?) ?? RadarTri.unknown,
      exitCountry: _nonEmpty(json['x']),
      speedAttempted: json['sd'] == true,
    );
  }
}

/// What one variant of a method did.
class RadarVariantResult {
  const RadarVariantResult({
    required this.id,
    required this.label,
    this.fam = RadarFam.auto,
    required this.status,
    this.reason,
    this.failedAt,
    this.numbers = const RadarNumbers(),
    this.detail,
    this.at = 0,
    this.full = true,
  });

  final String id;
  final String label;
  final RadarFam fam;
  final RadarStatus status;
  final String? reason;
  final RadarStep? failedAt;
  final RadarNumbers numbers;
  final String? detail;
  final int at;
  final bool full;

  RadarVariantResult copyWith({
    RadarStatus? status,
    String? reason,
    RadarStep? failedAt,
    RadarNumbers? numbers,
    String? detail,
    int? at,
  }) =>
      RadarVariantResult(
        id: id,
        label: label,
        fam: fam,
        status: status ?? this.status,
        reason: reason ?? this.reason,
        failedAt: failedAt ?? this.failedAt,
        numbers: numbers ?? this.numbers,
        detail: detail ?? this.detail,
        at: at ?? this.at,
        full: full,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'lb': label,
        'fa': fam.name,
        's': status.name,
        if (reason != null) 'r': reason,
        if (failedAt != null) 'fs': failedAt!.name,
        'n': numbers.toJson(),
        if (detail != null) 'd': detail,
        'at': at,
        if (!full) 'sw': true,
      };

  factory RadarVariantResult.fromJson(Map<String, dynamic> json) =>
      RadarVariantResult(
        id: json['id'] as String? ?? '',
        label: json['lb'] as String? ?? '',
        fam: RadarFam.parse(json['fa'] as String?),
        status: RadarStatus.parse(json['s'] as String?),
        reason: _nonEmpty(json['r']),
        failedAt: RadarStep.parse(json['fs'] as String?),
        numbers: RadarNumbers.fromJson(
          json['n'] is Map
              ? Map<String, dynamic>.from(json['n'] as Map)
              : null,
        ),
        detail: _nonEmpty(json['d']),
        at: (json['at'] as num?)?.toInt() ?? 0,
        full: json['sw'] != true,
      );
}

/// One method's standing in a run.
class RadarMethodResult {
  const RadarMethodResult({
    required this.id,
    this.status = RadarStatus.waiting,
    this.reason,
    this.step,
    this.stepNote,
    this.variants = const [],
    this.pending = 0,
    this.updatedAt = 0,
  });

  final String id;
  final RadarStatus status;
  final String? reason;

  /// Live step while [status] is checking, and what it is doing in words.
  final RadarStep? step;
  final String? stepNote;
  final List<RadarVariantResult> variants;
  final int pending;
  final int updatedAt;

  /// The variant that speaks for the method: the best healthy one, else the
  /// furthest-going failure.
  RadarVariantResult? get best => radarRepresentative(variants);

  RadarMethodResult copyWith({
    RadarStatus? status,
    String? reason,
    bool clearReason = false,
    RadarStep? step,
    bool clearStep = false,
    String? stepNote,
    bool clearStepNote = false,
    List<RadarVariantResult>? variants,
    int? pending,
    int? updatedAt,
  }) =>
      RadarMethodResult(
        id: id,
        status: status ?? this.status,
        reason: clearReason ? null : (reason ?? this.reason),
        step: clearStep ? null : (step ?? this.step),
        stepNote: clearStepNote ? null : (stepNote ?? this.stepNote),
        variants: variants ?? this.variants,
        pending: pending ?? this.pending,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        's': status.name,
        if (reason != null) 'r': reason,
        if (variants.isNotEmpty) 'v': variants.map((v) => v.toJson()).toList(),
        if (pending > 0) 'p': pending,
        'u': updatedAt,
      };

  factory RadarMethodResult.fromJson(Map<String, dynamic> json) {
    final rawVariants = json['v'];
    return RadarMethodResult(
      id: json['id'] as String? ?? '',
      status: RadarStatus.parse(json['s'] as String?),
      reason: _nonEmpty(json['r']),
      variants: rawVariants is List
          ? rawVariants
              .whereType<Map>()
              .map((v) => RadarVariantResult.fromJson(
                    Map<String, dynamic>.from(v),
                  ))
              .toList(growable: false)
          : const [],
      pending: (json['p'] as num?)?.toInt() ?? 0,
      updatedAt: (json['u'] as num?)?.toInt() ?? 0,
    );
  }
}

/// «اینترنت شما»: what the line itself can do. A null field is "not measured
/// yet"; a measured unknown is [RadarTri.unknown] — kept apart so the card can
/// fill in honestly.
class LineFacts {
  const LineFacts({
    this.netType,
    this.operator,
    this.metered,
    this.validated,
    this.captive,
    this.privateDns,
    this.intl,
    this.domestic,
    this.v4,
    this.v6,
    this.v4Ms,
    this.v6Ms,
    this.tcpOk,
    this.tcpTotal,
    this.tcpMs,
    this.udp,
    this.udpWhy,
    this.quic,
    this.dnsMs,
    this.dnsTampered,
    this.doh,
    this.tlsMs,
    this.sniFilter,
    this.http,
    this.httpTampered,
    this.https,
    this.rttMs,
    this.clockSkewS,
    this.mbps,
  });

  final String? netType;
  final String? operator;
  final bool? metered;
  final bool? validated;
  final bool? captive;
  final bool? privateDns;
  final RadarTri? intl;
  final RadarTri? domestic;
  final FamState? v4;
  final FamState? v6;
  final int? v4Ms;
  final int? v6Ms;
  final int? tcpOk;
  final int? tcpTotal;
  final int? tcpMs;
  final RadarTri? udp;
  final String? udpWhy;
  final RadarTri? quic;
  final int? dnsMs;
  final RadarTri? dnsTampered;
  final RadarTri? doh;
  final int? tlsMs;
  final RadarTri? sniFilter;
  final RadarTri? http;
  final RadarTri? httpTampered;
  final RadarTri? https;

  /// Median TCP handshake to foreign targets — called "line delay" on screen,
  /// never "ping".
  final int? rttMs;
  final int? clockSkewS;

  /// The line's own short download sample.
  final double? mbps;

  LineFacts copyWith({
    String? netType,
    String? operator,
    bool? metered,
    bool? validated,
    bool? captive,
    bool? privateDns,
    RadarTri? intl,
    RadarTri? domestic,
    FamState? v4,
    FamState? v6,
    int? v4Ms,
    int? v6Ms,
    int? tcpOk,
    int? tcpTotal,
    int? tcpMs,
    RadarTri? udp,
    String? udpWhy,
    RadarTri? quic,
    int? dnsMs,
    RadarTri? dnsTampered,
    RadarTri? doh,
    int? tlsMs,
    RadarTri? sniFilter,
    RadarTri? http,
    RadarTri? httpTampered,
    RadarTri? https,
    int? rttMs,
    int? clockSkewS,
    double? mbps,
  }) =>
      LineFacts(
        netType: netType ?? this.netType,
        operator: operator ?? this.operator,
        metered: metered ?? this.metered,
        validated: validated ?? this.validated,
        captive: captive ?? this.captive,
        privateDns: privateDns ?? this.privateDns,
        intl: intl ?? this.intl,
        domestic: domestic ?? this.domestic,
        v4: v4 ?? this.v4,
        v6: v6 ?? this.v6,
        v4Ms: v4Ms ?? this.v4Ms,
        v6Ms: v6Ms ?? this.v6Ms,
        tcpOk: tcpOk ?? this.tcpOk,
        tcpTotal: tcpTotal ?? this.tcpTotal,
        tcpMs: tcpMs ?? this.tcpMs,
        udp: udp ?? this.udp,
        udpWhy: udpWhy ?? this.udpWhy,
        quic: quic ?? this.quic,
        dnsMs: dnsMs ?? this.dnsMs,
        dnsTampered: dnsTampered ?? this.dnsTampered,
        doh: doh ?? this.doh,
        tlsMs: tlsMs ?? this.tlsMs,
        sniFilter: sniFilter ?? this.sniFilter,
        http: http ?? this.http,
        httpTampered: httpTampered ?? this.httpTampered,
        https: https ?? this.https,
        rttMs: rttMs ?? this.rttMs,
        clockSkewS: clockSkewS ?? this.clockSkewS,
        mbps: mbps ?? this.mbps,
      );

  Map<String, dynamic> toJson() => {
        if (netType != null) 'nt': netType,
        if (operator != null) 'op': operator,
        if (metered != null) 'me': metered,
        if (validated != null) 'va': validated,
        if (captive != null) 'ca': captive,
        if (privateDns != null) 'pd': privateDns,
        if (intl != null) 'in': intl!.name,
        if (domestic != null) 'do': domestic!.name,
        if (v4 != null) 'v4': v4!.name,
        if (v6 != null) 'v6': v6!.name,
        if (v4Ms != null) 'v4m': v4Ms,
        if (v6Ms != null) 'v6m': v6Ms,
        if (tcpOk != null) 'to': tcpOk,
        if (tcpTotal != null) 'tt': tcpTotal,
        if (tcpMs != null) 'tm': tcpMs,
        if (udp != null) 'u': udp!.name,
        if (udpWhy != null) 'uw': udpWhy,
        if (quic != null) 'q': quic!.name,
        if (dnsMs != null) 'dm': dnsMs,
        if (dnsTampered != null) 'dt': dnsTampered!.name,
        if (doh != null) 'dh': doh!.name,
        if (tlsMs != null) 'tl': tlsMs,
        if (sniFilter != null) 'sf': sniFilter!.name,
        if (http != null) 'h': http!.name,
        if (httpTampered != null) 'ht': httpTampered!.name,
        if (https != null) 'hs': https!.name,
        if (rttMs != null) 'r': rttMs,
        if (clockSkewS != null) 'cs': clockSkewS,
        if (mbps != null) 'ms': mbps,
      };

  factory LineFacts.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const LineFacts();
    int? asInt(Object? v) => (v is num) ? v.toInt() : null;
    double? asDouble(Object? v) => (v is num && !v.isNaN) ? v.toDouble() : null;
    bool? asBool(Object? v) => v is bool ? v : null;
    String? str(String key) => _nonEmpty(json[key]);
    RadarTri? tri(String key) => RadarTri.parse(str(key));
    return LineFacts(
      netType: str('nt'),
      operator: str('op'),
      metered: asBool(json['me']),
      validated: asBool(json['va']),
      captive: asBool(json['ca']),
      privateDns: asBool(json['pd']),
      intl: tri('in'),
      domestic: tri('do'),
      v4: FamState.parse(str('v4')),
      v6: FamState.parse(str('v6')),
      v4Ms: asInt(json['v4m']),
      v6Ms: asInt(json['v6m']),
      tcpOk: asInt(json['to']),
      tcpTotal: asInt(json['tt']),
      tcpMs: asInt(json['tm']),
      udp: tri('u'),
      udpWhy: str('uw'),
      quic: tri('q'),
      dnsMs: asInt(json['dm']),
      dnsTampered: tri('dt'),
      doh: tri('dh'),
      tlsMs: asInt(json['tl']),
      sniFilter: tri('sf'),
      http: tri('h'),
      httpTampered: tri('ht'),
      https: tri('hs'),
      rttMs: asInt(json['r']),
      clockSkewS: asInt(json['cs']),
      mbps: asDouble(json['ms']),
    );
  }
}

/// Why a run ended. Anything but [done] means the results are partial.
enum RadarEndReason {
  done,
  stopped,
  networkChanged,
  lineDown,
  vpnStarted,
  interrupted;

  static RadarEndReason? parse(String? value) {
    for (final e in RadarEndReason.values) {
      if (e.name == value) return e;
    }
    return null;
  }
}

/// One Radar run on one network. Never mixed with another network's run.
class RadarRun {
  const RadarRun({
    required this.id,
    this.netKey = '',
    required this.netLabel,
    required this.startedAt,
    this.finishedAt,
    this.end,
    this.line = const LineFacts(),
    this.methods = const {},
    this.pausedLabel,
    this.restored = false,
  });

  final String id;

  /// Coarse network key (`wifi`, `cell|MCI`, ...) used to keep runs from
  /// different networks apart and to pick "this network's" latest run. Never
  /// contains an SSID, IP address or any other identifier.
  final String netKey;

  /// "Wi-Fi" or the operator — what the user recognises, never an SSID.
  final String netLabel;
  final int startedAt;
  final int? finishedAt;
  final RadarEndReason? end;
  final LineFacts line;
  final Map<String, RadarMethodResult> methods;

  /// Our own VPN that was paused for the run, if any.
  final String? pausedLabel;
  final bool restored;

  bool get partial => end != null && end != RadarEndReason.done;

  RadarRun copyWith({
    String? id,
    String? netKey,
    String? netLabel,
    int? startedAt,
    int? finishedAt,
    RadarEndReason? end,
    LineFacts? line,
    Map<String, RadarMethodResult>? methods,
    String? pausedLabel,
    bool? restored,
  }) =>
      RadarRun(
        id: id ?? this.id,
        netKey: netKey ?? this.netKey,
        netLabel: netLabel ?? this.netLabel,
        startedAt: startedAt ?? this.startedAt,
        finishedAt: finishedAt ?? this.finishedAt,
        end: end ?? this.end,
        line: line ?? this.line,
        methods: methods ?? this.methods,
        pausedLabel: pausedLabel ?? this.pausedLabel,
        restored: restored ?? this.restored,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (netKey.isNotEmpty) 'nk': netKey,
        'nl': netLabel,
        'st': startedAt,
        if (finishedAt != null) 'fi': finishedAt,
        if (end != null) 'end': end!.name,
        'line': line.toJson(),
        'm': methods.values.map((m) => m.toJson()).toList(),
        if (pausedLabel != null) 'pz': pausedLabel,
        if (restored) 'rs': true,
      };

  factory RadarRun.fromJson(Map<String, dynamic> json) {
    final rawMethods = json['m'];
    final methods = <String, RadarMethodResult>{};
    if (rawMethods is List) {
      for (final raw in rawMethods.whereType<Map>()) {
        final m = RadarMethodResult.fromJson(Map<String, dynamic>.from(raw));
        if (m.id.isNotEmpty) methods[m.id] = m;
      }
    }
    return RadarRun(
      id: json['id'] as String? ?? '',
      netKey: json['nk'] as String? ?? '',
      netLabel: json['nl'] as String? ?? '',
      startedAt: (json['st'] as num?)?.toInt() ?? 0,
      finishedAt: (json['fin'] as num?)?.toInt() ??
          (json['fi'] as num?)?.toInt(),
      end: RadarEndReason.parse(json['end'] as String?),
      line: LineFacts.fromJson(
        json['line'] is Map
            ? Map<String, dynamic>.from(json['line'] as Map)
            : null,
      ),
      methods: methods,
      pausedLabel: _nonEmpty(json['pz']),
      restored: json['rs'] == true,
    );
  }
}

/// Method metadata used by the summary and the screen.
class RadarMethodInfo {
  const RadarMethodInfo({
    required this.id,
    required this.title,
    required this.kind,
    this.evidence = RadarEvidence.data,
  });

  final String id;
  final String title;
  final RadarMethodKind kind;
  final RadarEvidence evidence;
}

/// The order methods are tested in: quick responders first so the user gets a
/// usable answer early even if they stop the run.
const List<RadarMethodInfo> kRadarMethods = [
  RadarMethodInfo(
    id: 'warp',
    title: 'WARP',
    kind: RadarMethodKind.tunnel,
  ),
  RadarMethodInfo(
    id: 'psiphon',
    title: 'سایفون توربو',
    kind: RadarMethodKind.tunnel,
  ),
  RadarMethodInfo(
    id: 'singbox',
    title: 'سرور فعال (sing-box)',
    kind: RadarMethodKind.tunnel,
  ),
  RadarMethodInfo(
    id: 'openvpn',
    title: 'OpenVPN',
    kind: RadarMethodKind.tunnel,
  ),
  RadarMethodInfo(
    id: 'urnetwork',
    title: 'URnetwork',
    kind: RadarMethodKind.tunnel,
  ),
  RadarMethodInfo(
    id: 'lantern',
    title: 'Lantern',
    kind: RadarMethodKind.tunnel,
  ),
  RadarMethodInfo(
    id: 'geph',
    title: 'Geph',
    kind: RadarMethodKind.tunnel,
  ),
  RadarMethodInfo(
    id: 'tor',
    title: 'Tor',
    kind: RadarMethodKind.tunnel,
  ),
];

RadarMethodInfo? radarMethodInfo(String id) {
  for (final m in kRadarMethods) {
    if (m.id == id) return m;
  }
  return null;
}

String radarMethodTitle(String id) => radarMethodInfo(id)?.title ?? id;

// ---- words -----------------------------------------------------------------

String radarStatusLabel(RadarStatus s) => switch (s) {
      RadarStatus.waiting => 'در انتظار',
      RadarStatus.checking => 'در حال بررسی',
      RadarStatus.works => 'کار می‌کند',
      RadarStatus.weak => 'ضعیف',
      RadarStatus.failed => 'کار نمی‌کند',
      RadarStatus.needsSetup => 'راه‌اندازی نشده',
      RadarStatus.notInstalled => 'نصب نیست',
      RadarStatus.serviceDown => 'سرویس در دسترس نیست',
      RadarStatus.notApplicable => 'مناسب این اینترنت نیست',
      RadarStatus.onDemand => 'تست با اجازهٔ شما',
      RadarStatus.cancelled => 'لغو شد',
      RadarStatus.inconclusive => 'نامشخص',
      RadarStatus.upcoming => 'به‌زودی',
    };

String radarStepLabel(RadarStep? s) => switch (s) {
      RadarStep.preparing || null => 'آماده‌سازی',
      RadarStep.connecting => 'در حال اتصال',
      RadarStep.measuring => 'سنجش',
    };

String radarNetLabel(LineFacts l) {
  final type = l.netType;
  if (type == 'wifi') return 'Wi-Fi';
  if (type == 'cell') return l.operator ?? 'اینترنت همراه';
  if (type == 'ethernet') return 'Ethernet';
  if (type == 'other') return 'شبکه';
  return 'شبکه';
}

String? _nonEmpty(Object? value) {
  if (value is! String) return null;
  final s = value.trim();
  return s.isEmpty ? null : s;
}

// ---- formatting helpers shared by the screen and the detail dialogs -------

String? formatMs(int? v) => v == null ? null : '$v ms';

String? formatMbps(double? v) =>
    v == null ? null : '${v.toStringAsFixed(1)} Mbps';

String? formatStability(RadarNumbers n) {
  final ok = n.stabilityOk;
  final total = n.stabilityTotal;
  if (ok == null || total == null) return null;
  return '$ok از $total';
}

String formatMmss(int milliseconds) {
  final s = (milliseconds ~/ 1000).clamp(0, 1 << 30);
  final m = s ~/ 60;
  final sec = s % 60;
  return '$m:${sec.toString().padLeft(2, '0')}';
}

String formatAgo(int timestamp, {int? now}) {
  final diff = ((now ?? DateTime.now().millisecondsSinceEpoch) - timestamp)
      .clamp(0, 1 << 62);
  final m = diff ~/ 60000;
  if (m < 1) return 'همین الان';
  if (m < 60) return '$m دقیقه پیش';
  if (m < 24 * 60) return '${m ~/ 60} ساعت پیش';
  return '${m ~/ (24 * 60)} روز پیش';
}

String countryFlag(String? cc) {
  if (cc == null || cc.length != 2) return '';
  final upper = cc.toUpperCase();
  if (!RegExp(r'^[A-Z]{2}$').hasMatch(upper)) return '';
  final a = String.fromCharCode(0x1F1E6 + upper.codeUnitAt(0) - 65);
  final b = String.fromCharCode(0x1F1E6 + upper.codeUnitAt(1) - 65);
  return '$a$b';
}

String countryLabel(String? cc) {
  final flag = countryFlag(cc);
  final code = cc?.toUpperCase();
  if (code == null || !RegExp(r'^[A-Z]{2}$').hasMatch(code)) return '';
  return flag.isEmpty ? code : '$flag $code';
}

/// One chip on the «اینترنت شما» card.
class LineChipData {
  const LineChipData(this.label, this.value, this.good);

  final String label;
  final String? value;
  final bool? good;

  /// Null while a probe has not reported yet.
  bool get pending => value == null;
}

/// Short facts shown as chips on the line card.
List<LineChipData> lineChips(LineFacts l) {
  (String?, bool?) triWord(RadarTri? t, String yes, String no) =>
      switch (t) {
        null => (null, null),
        RadarTri.yes => (yes, true),
        RadarTri.no => (no, false),
        RadarTri.unknown => ('نامشخص', null),
      };

  (String?, bool?) famWord(FamState? f) => switch (f) {
        null => (null, null),
        FamState.works => ('✓', true),
        FamState.broken => ('کار نمی‌کند', false),
        FamState.none => ('ندارد', null),
      };

  final net = switch (l.netType) {
    'wifi' => 'Wi-Fi',
    'cell' => l.operator ?? 'اینترنت همراه',
    'ethernet' => 'Ethernet',
    null => null,
    _ => 'شبکه',
  };
  final v4 = famWord(l.v4);
  final v6 = famWord(l.v6);
  final udp = triWord(l.udp, 'باز', 'بسته');
  final quic = triWord(l.quic, 'کار می‌کند', 'بسته');
  final dns = triWord(l.dnsTampered, 'دستکاری‌شده', 'سالم');
  final sni = triWord(l.sniFilter, 'دارد', 'ندارد');
  return [
    LineChipData('شبکه', net, null),
    LineChipData('IPv4', v4.$1, v4.$2),
    LineChipData('IPv6', v6.$1, v6.$2),
    LineChipData('UDP', udp.$1, udp.$2),
    LineChipData('QUIC', quic.$1, quic.$2),
    LineChipData(
      'DNS',
      dns.$1,
      dns.$2 == null ? null : !dns.$2!,
    ),
    LineChipData(
      'فیلتر نام سایت',
      sni.$1,
      sni.$2 == null ? null : !sni.$2!,
    ),
    LineChipData('تأخیر خط', formatMs(l.rttMs), null),
    LineChipData('سرعت مستقیم', formatMbps(l.mbps), null),
  ];
}

/// One short line under a method's name: numbers when it works, the live step
/// while it runs, else why.
String radarMethodLine(RadarMethodResult m) {
  final info = radarMethodInfo(m.id);
  if (m.status == RadarStatus.checking ||
      (m.step != null && !m.status.finished)) {
    return [radarStepLabel(m.step), m.stepNote]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .join(' · ');
  }
  if (m.step != null && m.status.healthy) {
    return m.stepNote ?? radarStepLabel(m.step);
  }
  if (m.status.healthy && info?.evidence == RadarEvidence.handshake) {
    return 'تأیید تا مرحلهٔ دست‌دهی';
  }
  if (m.status.healthy) {
    final n = m.best?.numbers ?? const RadarNumbers();
    final parts = <String>[
      if ((m.best?.label ?? '').isNotEmpty && m.variants.length > 1)
        m.best!.label,
      if (n.latencyMs != null) 'تأخیر ${n.latencyMs} ms',
      if (formatStability(n) != null) 'پایداری ${formatStability(n)}',
      if (n.mbps != null) formatMbps(n.mbps)!,
      if (countryFlag(n.exitCountry).isNotEmpty) countryFlag(n.exitCountry),
    ];
    final base = parts.join(' · ');
    final text = base.isEmpty ? (m.reason ?? '') : base;
    if (m.status == RadarStatus.weak && m.reason != null) {
      return '${m.reason} · $text';
    }
    return text;
  }
  return m.reason ?? '';
}

// ---- rules (pure, so they can be unit-tested) ------------------------------

const List<RadarStatus> _radarRankOrder = [
  RadarStatus.works,
  RadarStatus.weak,
  RadarStatus.checking,
  RadarStatus.waiting,
  RadarStatus.cancelled,
  RadarStatus.inconclusive,
  RadarStatus.serviceDown,
  RadarStatus.failed,
  RadarStatus.onDemand,
  RadarStatus.needsSetup,
  RadarStatus.notInstalled,
  RadarStatus.notApplicable,
  RadarStatus.upcoming,
];

int radarRank(RadarStatus s) {
  final i = _radarRankOrder.indexOf(s);
  return i < 0 ? _radarRankOrder.length : i;
}

/// One working variant is enough for "works". With nothing healthy yet and
/// variants still to run, it is waiting. Otherwise the most telling of the rest.
RadarStatus radarAggregate(List<RadarVariantResult> variants, int pending) {
  final statuses = variants.map((v) => v.status).toList();
  if (statuses.contains(RadarStatus.works)) return RadarStatus.works;
  if (statuses.contains(RadarStatus.weak)) return RadarStatus.weak;
  if (pending > 0 || statuses.isEmpty) return RadarStatus.waiting;
  statuses.sort((a, b) => radarRank(a).compareTo(radarRank(b)));
  return statuses.first;
}

/// Healthy, fully measured exits first; compare throughput before delay.
RadarVariantResult? radarRepresentative(List<RadarVariantResult> variants) {
  if (variants.isEmpty) return null;
  final sorted = [...variants]..sort((a, b) {
      var c = radarRank(a.status).compareTo(radarRank(b.status));
      if (c != 0) return c;
      c = (a.full ? 0 : 1).compareTo(b.full ? 0 : 1);
      if (c != 0) return c;
      c = (b.numbers.mbps ?? -1.0).compareTo(a.numbers.mbps ?? -1.0);
      if (c != 0) return c;
      c = (a.numbers.latencyMs ?? 1 << 30)
          .compareTo(b.numbers.latencyMs ?? 1 << 30);
      if (c != 0) return c;
      return b.at.compareTo(a.at);
    });
  return sorted.first;
}

enum RadarWeakness {
  noFiltered,
  iranExit,
  unstable,
  slowResponse,
  slowSpeed,
}

String radarWeaknessText(RadarWeakness w) => switch (w) {
      RadarWeakness.noFiltered =>
        'وصل می‌شود، ولی سایت فیلترشده (یوتیوب) باز نشد',
      RadarWeakness.iranExit => 'وصل می‌شود، ولی خروجی در ایران است',
      RadarWeakness.unstable => 'ناپایدار: به بعضی درخواست‌ها جواب نداد',
      RadarWeakness.slowResponse => 'خیلی کند جواب می‌دهد',
      RadarWeakness.slowSpeed => 'سرعت خیلی کم است',
    };

/// The gates that turn a working measurement into "weak".
RadarWeakness? radarWeakness(
  RadarMethodKind kind,
  RadarNumbers n, {
  bool requireForeignExit = true,
}) {
  if (kind != RadarMethodKind.antisanction && n.filtered == RadarTri.no) {
    return RadarWeakness.noFiltered;
  }
  if (requireForeignExit &&
      kind != RadarMethodKind.unfilter &&
      (n.exitCountry ?? '').toUpperCase() == 'IR') {
    return RadarWeakness.iranExit;
  }
  if ((n.stabilityRate ?? 1.0) < 0.80) return RadarWeakness.unstable;
  if ((n.latencyMs ?? 0) > 3000) return RadarWeakness.slowResponse;
  if (n.mbps != null && n.mbps! < 0.3) return RadarWeakness.slowSpeed;
  return null;
}

/// One independent UDP probe: target, port, attempts, valid answers.
class RadarUdpProbe {
  const RadarUdpProbe(this.target, this.port, this.attempts, this.valid);

  final String target;
  final int port;
  final int attempts;
  final int valid;
}

enum RadarUdpWhy { answered, tcpDown, allSilent, notEnough }

class RadarUdpVerdict {
  const RadarUdpVerdict(this.udp, this.why, [this.answeredBy = const []]);

  final RadarTri udp;
  final RadarUdpWhy why;
  final List<String> answeredBy;
}

/// OPEN on one valid answer from abroad. CLOSED only when TCP to the same
/// servers works, at least three independent probes (two servers or more, two
/// ports or more) were each asked at least twice, and all stayed silent.
RadarUdpVerdict radarJudgeUdp(List<RadarUdpProbe> probes, bool tcpWorks) {
  final answered = probes.where((p) => p.valid > 0).toList();
  if (answered.isNotEmpty) {
    return RadarUdpVerdict(
      RadarTri.yes,
      RadarUdpWhy.answered,
      answered.map((p) => p.target).toSet().toList(),
    );
  }
  if (!tcpWorks) {
    return const RadarUdpVerdict(RadarTri.unknown, RadarUdpWhy.tcpDown);
  }
  final solid = probes.where((p) => p.attempts >= 2).toList();
  final independent = solid.map((p) => '${p.target}:${p.port}').toSet();
  final hosts = solid.map((p) => p.target).toSet().length;
  final ports = solid.map((p) => p.port).toSet().length;
  if (independent.length >= 3 && hosts >= 2 && ports >= 2) {
    return const RadarUdpVerdict(RadarTri.no, RadarUdpWhy.allSilent);
  }
  return const RadarUdpVerdict(RadarTri.unknown, RadarUdpWhy.notEnough);
}
