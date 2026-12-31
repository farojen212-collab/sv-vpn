import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'embedded_cores_service.dart';

/// WARP / Aether 2.5.0 launch options, persisted on the device.
///
/// Every field maps onto a real `AETHER_*` environment variable consumed by the
/// bundled engine (see `android/.../EmbeddedCores.kt`). Defaults reproduce the
/// behaviour of SV VPN 1.7.x: MASQUE over the automatic carrier ladder, turbo
/// scan, IPv4, firewall noize profile.
@immutable
class WarpOptions {
  const WarpOptions({
    this.protocol = 'masque',
    this.scan = 'turbo',
    this.ip = 'v4',
    this.transport = 'auto',
    this.ech = '',
    this.fragment = false,
    this.fragmentSize = 0,
    this.fragmentDelay = 0,
    this.noize = '',
    this.keepalive = 5,
    this.staleSecs = 120,
    this.validateSecs = 0,
    this.reconnectSecs = 0,
    this.quickReconnect = true,
    this.exitLoc = '',
    this.exitLocSecs = 60,
    this.peer = '',
    this.wgPeer = '',
    this.nat64 = '',
  });

  /// `masque`, `wg` or `gool` (WARP-in-WARP).
  final String protocol;

  /// `turbo`, `balanced`, `thorough`, `verified` or `ironclad`.
  final String scan;

  /// `v4`, `v6` or `both`.
  final String ip;

  /// `auto` (remembered carrier ladder), `h3` or `h2`.
  final String transport;

  /// Empty (off), `auto` or an explicit base64 ECHConfigList.
  final String ech;

  /// Force HTTP/2 ClientHello fragmentation (also enabled by the fragment
  /// carrier rung even when this toggle is off).
  final bool fragment;
  final int fragmentSize;
  final int fragmentDelay;

  /// Empty lets each protocol use its own default (MASQUE: `firewall`,
  /// WireGuard/gool: `balanced`). WG/gool accept `off`, `light`, `balanced`,
  /// `aggressive`.
  final String noize;

  final int keepalive;
  final int staleSecs;
  final int validateSecs;
  final int reconnectSecs;
  final bool quickReconnect;

  /// Aether exit-country allow/deny filter (e.g. `!IR,AZ,RU` or `DE,SE`).
  final String exitLoc;
  final int exitLocSecs;

  /// Optional forced endpoints (`ip:port`).
  final String peer;
  final String wgPeer;

  /// Optional NAT64 spec for gool.
  final String nat64;

  static const protocolChoices = ['masque', 'wg', 'gool'];
  static const scanChoices = [
    'turbo',
    'balanced',
    'thorough',
    'verified',
    'ironclad',
  ];
  static const ipChoices = ['v4', 'v6', 'both'];
  static const transportChoices = ['auto', 'h3', 'h2'];
  static const noizeChoices = ['', 'off', 'light', 'balanced', 'aggressive'];

  static String protocolLabel(String value) => switch (value) {
        'wg' => 'WireGuard',
        'gool' => 'WARP-in-WARP (gool)',
        _ => 'MASQUE',
      };

  static String scanLabel(String value) => switch (value) {
        'balanced' => 'متعادل',
        'thorough' => 'کامل (بهترین پینگ)',
        'verified' => 'تأییدشده (تست عمیق)',
        'ironclad' => 'تضمینی (تست واقعی داده)',
        _ => 'توربو',
      };

  static String ipLabel(String value) => switch (value) {
        'v6' => 'فقط IPv6',
        'both' => 'IPv4 + IPv6',
        _ => 'فقط IPv4',
      };

  static String transportLabel(String value) => switch (value) {
        'h3' => 'فقط HTTP/3 (QUIC)',
        'h2' => 'فقط HTTP/2 (TCP)',
        _ => 'خودکار (نردبان حامل‌ها)',
      };

  static String noizeLabel(String value) => switch (value) {
        'off' => 'خاموش',
        'light' => 'سبک',
        'aggressive' => 'تهاجمی',
        'balanced' => 'متعادل',
        _ => 'خودکار',
      };

  WarpOptions copyWith({
    String? protocol,
    String? scan,
    String? ip,
    String? transport,
    String? ech,
    bool? fragment,
    int? fragmentSize,
    int? fragmentDelay,
    String? noize,
    int? keepalive,
    int? staleSecs,
    int? validateSecs,
    int? reconnectSecs,
    bool? quickReconnect,
    String? exitLoc,
    int? exitLocSecs,
    String? peer,
    String? wgPeer,
    String? nat64,
  }) {
    return WarpOptions(
      protocol: protocol ?? this.protocol,
      scan: scan ?? this.scan,
      ip: ip ?? this.ip,
      transport: transport ?? this.transport,
      ech: ech ?? this.ech,
      fragment: fragment ?? this.fragment,
      fragmentSize: fragmentSize ?? this.fragmentSize,
      fragmentDelay: fragmentDelay ?? this.fragmentDelay,
      noize: noize ?? this.noize,
      keepalive: keepalive ?? this.keepalive,
      staleSecs: staleSecs ?? this.staleSecs,
      validateSecs: validateSecs ?? this.validateSecs,
      reconnectSecs: reconnectSecs ?? this.reconnectSecs,
      quickReconnect: quickReconnect ?? this.quickReconnect,
      exitLoc: exitLoc ?? this.exitLoc,
      exitLocSecs: exitLocSecs ?? this.exitLocSecs,
      peer: peer ?? this.peer,
      wgPeer: wgPeer ?? this.wgPeer,
      nat64: nat64 ?? this.nat64,
    );
  }

  Map<String, dynamic> toMap() => {
        'protocol': protocol,
        'scan': scan,
        'ip': ip,
        'transport': transport,
        'ech': ech,
        'fragment': fragment,
        'fragmentSize': fragmentSize,
        'fragmentDelay': fragmentDelay,
        'noize': noize,
        'keepalive': keepalive,
        'staleSecs': staleSecs,
        'validateSecs': validateSecs,
        'reconnectSecs': reconnectSecs,
        'quickReconnect': quickReconnect,
        'exitLoc': exitLoc,
        'exitLocSecs': exitLocSecs,
        'peer': peer,
        'wgPeer': wgPeer,
        'nat64': nat64,
      };

  factory WarpOptions.fromMap(Map<String, dynamic> map) {
    final defaults = const WarpOptions();
    int intOf(String key, int fallback) {
      final v = map[key];
      return v is num ? v.toInt() : fallback;
    }

    String enumOf(String key, List<String> allowed, String fallback) {
      final v = map[key];
      return v is String && allowed.contains(v) ? v : fallback;
    }

    final protocol = enumOf('protocol', protocolChoices, defaults.protocol);
    // Older builds exposed Aether's legacy `stealth` scan name; the engine
    // renamed it to `verified`.
    var scan = enumOf('scan', scanChoices, defaults.scan);
    if (map['scan'] == 'stealth') scan = 'verified';
    // The builder only offers WG/gool noize profiles; a value left over from
    // another protocol is dropped so the engine falls back to its own default.
    var noize = map['noize'] is String ? (map['noize'] as String) : '';
    if (noize.isNotEmpty && !noizeChoices.contains(noize)) noize = '';
    return WarpOptions(
      protocol: protocol,
      scan: scan,
      ip: enumOf('ip', ipChoices, defaults.ip),
      transport: enumOf('transport', transportChoices, defaults.transport),
      ech: map['ech'] is String ? (map['ech'] as String).trim() : '',
      fragment: map['fragment'] == true,
      fragmentSize: intOf('fragmentSize', 0).clamp(0, 65535),
      fragmentDelay: intOf('fragmentDelay', 0).clamp(0, 10000),
      noize: noize,
      keepalive: intOf('keepalive', defaults.keepalive).clamp(0, 3600),
      staleSecs: intOf('staleSecs', defaults.staleSecs).clamp(10, 3600),
      validateSecs: intOf('validateSecs', 0).clamp(0, 3600),
      reconnectSecs: intOf('reconnectSecs', 0).clamp(0, 3600),
      quickReconnect: map['quickReconnect'] != false,
      exitLoc: map['exitLoc'] is String ? (map['exitLoc'] as String).trim() : '',
      exitLocSecs: intOf('exitLocSecs', defaults.exitLocSecs).clamp(5, 3600),
      peer: map['peer'] is String ? (map['peer'] as String).trim() : '',
      wgPeer: map['wgPeer'] is String ? (map['wgPeer'] as String).trim() : '',
      nat64: map['nat64'] is String ? (map['nat64'] as String).trim() : '',
    );
  }

  /// JSON map forwarded to Kotlin. Only non-default/valid extras are added so
  /// the native side keeps applying its own safe defaults.
  Map<String, dynamic> toNativeOptions() {
    final out = <String, dynamic>{
      'protocol': protocol,
      'scan': scan,
      'ip': ip,
      'transport': transport,
    };
    if (ech.isNotEmpty) out['ech'] = ech;
    if (fragment) out['fragment'] = true;
    if (fragment && fragmentSize > 0) out['fragmentSize'] = fragmentSize;
    if (fragment && fragmentDelay > 0) out['fragmentDelay'] = fragmentDelay;
    if (noize.isNotEmpty && protocol != 'masque') out['noize'] = noize;
    if (protocol == 'wg' || protocol == 'gool') {
      if (keepalive != 5) out['keepalive'] = keepalive;
      if (staleSecs != 120) out['staleSecs'] = staleSecs;
    }
    if (protocol == 'masque') {
      if (validateSecs > 0) out['validateSecs'] = validateSecs;
      if (reconnectSecs > 0) out['reconnectSecs'] = reconnectSecs;
    }
    if (!quickReconnect) out['quickReconnect'] = false;
    if (exitLoc.isNotEmpty) {
      out['exitLoc'] = exitLoc;
      out['exitLocSecs'] = exitLocSecs;
    }
    if (peer.isNotEmpty) out['peer'] = peer;
    if (wgPeer.isNotEmpty) out['wgPeer'] = wgPeer;
    if (protocol == 'gool' && nat64.isNotEmpty) out['nat64'] = nat64;
    return out;
  }

  @override
  bool operator ==(Object other) =>
      other is WarpOptions &&
      jsonEncode(toMap()) == jsonEncode(other.toMap());

  @override
  int get hashCode => Object.hashAll(toMap().values);
}

/// Tor / Arti launch options for the bundled Aether core.
@immutable
class TorOptions {
  const TorOptions({
    this.country = 'ir',
    this.bridgeMode = 'auto',
    this.bridgeLines = '',
    this.directSecs = 45,
    this.stallSecs = 75,
    this.bridgeSecs = 180,
  });

  /// Two-letter ISO country used when asking BridgeDB for bridges.
  final String country;

  /// `auto` (use BridgeDB automatically, direct path allowed first),
  /// `off` (direct only), or `manual` (only the supplied bridge lines).
  final String bridgeMode;
  final String bridgeLines;
  final int directSecs;
  final int stallSecs;
  final int bridgeSecs;

  static const bridgeModes = ['auto', 'off', 'manual'];

  static String bridgeModeLabel(String value) => switch (value) {
        'off' => 'بدون پل (فقط مسیر مستقیم)',
        'manual' => 'پل‌های دستی',
        _ => 'خودکار (BridgeDB)',
      };

  /// Normalises user-pasted bridge lines the same way Aether's
  /// `read_bridge_lines` does: trim, drop blanks/comments and an optional
  /// leading `Bridge `.
  static List<String> parseBridgeLines(String text) {
    final lines = <String>[];
    for (final raw in text.split(RegExp(r'[\r\n;]+'))) {
      var line = raw.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      if (line.startsWith('Bridge ')) {
        line = line.substring(7).trim();
      } else if (line.startsWith('bridge ')) {
        line = line.substring(7).trim();
      }
      if (line.isNotEmpty) lines.add(line);
    }
    return lines;
  }

  TorOptions copyWith({
    String? country,
    String? bridgeMode,
    String? bridgeLines,
    int? directSecs,
    int? stallSecs,
    int? bridgeSecs,
  }) {
    return TorOptions(
      country: country ?? this.country,
      bridgeMode: bridgeMode ?? this.bridgeMode,
      bridgeLines: bridgeLines ?? this.bridgeLines,
      directSecs: directSecs ?? this.directSecs,
      stallSecs: stallSecs ?? this.stallSecs,
      bridgeSecs: bridgeSecs ?? this.bridgeSecs,
    );
  }

  Map<String, dynamic> toMap() => {
        'country': country,
        'bridgeMode': bridgeMode,
        'bridgeLines': bridgeLines,
        'directSecs': directSecs,
        'stallSecs': stallSecs,
        'bridgeSecs': bridgeSecs,
      };

  factory TorOptions.fromMap(Map<String, dynamic> map) {
    const defaults = TorOptions();
    int intOf(String key, int fallback) =>
        map[key] is num ? (map[key] as num).toInt() : fallback;
    var country = map['country'] is String
        ? (map['country'] as String).trim().toLowerCase()
        : 'ir';
    country = country.replaceAll(RegExp(r'[^a-z]'), '');
    if (country.length != 2) country = 'ir';
    final mode = map['bridgeMode'] is String &&
            bridgeModes.contains(map['bridgeMode'])
        ? map['bridgeMode'] as String
        : 'auto';
    return TorOptions(
      country: country,
      bridgeMode: mode,
      bridgeLines:
          map['bridgeLines'] is String ? map['bridgeLines'] as String : '',
      directSecs: intOf('directSecs', defaults.directSecs).clamp(15, 150),
      stallSecs: intOf('stallSecs', defaults.stallSecs).clamp(20, 240),
      bridgeSecs: intOf('bridgeSecs', defaults.bridgeSecs).clamp(45, 360),
    );
  }

  Map<String, dynamic> toNativeOptions() {
    final lines = parseBridgeLines(bridgeLines);
    final effectiveMode =
        bridgeMode == 'manual' && lines.isEmpty ? 'auto' : bridgeMode;
    return {
      'torCountry': country,
      'torBridgeMode': effectiveMode,
      if (effectiveMode == 'manual') 'torBridges': lines.join(';'),
      'torDirectSecs': directSecs,
      'torStallSecs': stallSecs,
      'torBridgeSecs': bridgeSecs,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is TorOptions && jsonEncode(toMap()) == jsonEncode(other.toMap());

  @override
  int get hashCode => Object.hashAll(toMap().values);
}

/// Persists [WarpOptions] and [TorOptions] and exposes them as native launch
/// options for the embedded cores.
class EngineOptionsService extends ChangeNotifier {
  static const String prefsKey = 'sv_engine_options_v1';

  WarpOptions _warp = const WarpOptions();
  TorOptions _tor = const TorOptions();
  bool _loaded = false;

  WarpOptions get warp => _warp;
  TorOptions get tor => _tor;
  bool get loaded => _loaded;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final map = Map<String, dynamic>.from(decoded);
          final w = map['warp'];
          final t = map['tor'];
          if (w is Map) {
            _warp = WarpOptions.fromMap(Map<String, dynamic>.from(w));
          }
          if (t is Map) {
            _tor = TorOptions.fromMap(Map<String, dynamic>.from(t));
          }
        }
      }
    } catch (_) {
      // Corrupt preferences fall back to the safe defaults.
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> saveWarp(WarpOptions options) async {
    _warp = options;
    await _persist();
    notifyListeners();
  }

  Future<void> saveTor(TorOptions options) async {
    _tor = options;
    await _persist();
    notifyListeners();
  }

  Future<void> reset() async {
    _warp = const WarpOptions();
    _tor = const TorOptions();
    await _persist();
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        prefsKey,
        jsonEncode({'warp': _warp.toMap(), 'tor': _tor.toMap()}),
      );
    } catch (_) {
      // A failed write still keeps the in-memory value for this session.
    }
  }

  /// Native launch options for [kind], consumed by `EmbeddedCores.kt`.
  Map<String, dynamic> startOptions(EmbeddedCoreKind kind) => switch (kind) {
        EmbeddedCoreKind.warp => _warp.toNativeOptions(),
        EmbeddedCoreKind.tor => _tor.toNativeOptions(),
        _ => const <String, dynamic>{},
      };

  /// Serialised backup of the engine options.
  String exportJson() => const JsonEncoder.withIndent('  ').convert({
        'warp': _warp.toMap(),
        'tor': _tor.toMap(),
      });

  /// Restores options from [exportJson] output. Throws [FormatException] for
  /// malformed input.
  Future<void> importJson(String raw) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('JSON نامعتبر است.');
    }
    if (decoded is! Map) {
      throw const FormatException('ساختار پشتیبان باید یک شیء JSON باشد.');
    }
    final map = Map<String, dynamic>.from(decoded);
    if (map['warp'] is Map) {
      _warp = WarpOptions.fromMap(Map<String, dynamic>.from(map['warp'] as Map));
    }
    if (map['tor'] is Map) {
      _tor = TorOptions.fromMap(Map<String, dynamic>.from(map['tor'] as Map));
    }
    await _persist();
    notifyListeners();
  }
}
