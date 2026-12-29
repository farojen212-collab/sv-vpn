import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sing_box/sing_box.dart';

import '../utils/format.dart';
import 'openvpn_controller.dart';

/// A public source that publishes proxy share links collected from Telegram
/// channels or other public aggregators.
class FreeConfigSource {
  const FreeConfigSource({
    required this.id,
    required this.title,
    this.urls = const [],
    this.maxBytes = 256 * 1024,
    this.telegram = false,
    this.optional = false,
    this.shortTitle,
    this.asset,
    this.aggregateUrls = false,
  });

  final String id;
  final String title;

  /// Mirrors tried in order until one responds.
  final List<String> urls;

  /// Maximum body size read from the source. Plain-text sources are truncated
  /// safely at a line boundary; base64 sources are only decoded when complete.
  final int maxBytes;

  /// Direct `t.me/s/<channel>` preview (blocked in Iran without a VPN).
  final bool telegram;

  /// Optional sources do not count as failures when unreachable.
  final bool optional;

  /// Short label stored in saved config names (e.g. `Outline`, `Mahsa NG`).
  final String? shortTitle;

  /// Bundled fallback text (Flutter asset) used when the live source is
  /// unreachable, e.g. the Shadowmere/Outline snapshot filtered in Iran or
  /// the Amnezia WireGuard seed shared by the public Amnezia app.
  final String? asset;

  /// Fetch every URL and combine the bodies instead of stopping at the first
  /// successful mirror (used for paginated APIs such as Shadowmere).
  final bool aggregateUrls;
}

enum FreeSyncPhase { idle, fetching, testing, saving }

/// Result of the last successful sync, persisted between launches.
class FreeSyncSummary {
  const FreeSyncSummary({
    required this.working,
    required this.tested,
    required this.sourcesOk,
    required this.sourcesTotal,
    required this.candidates,
    required this.timestamp,
  });

  final int working;
  final int tested;
  final int sourcesOk;
  final int sourcesTotal;
  final int candidates;
  final DateTime timestamp;

  Map<String, dynamic> toJson() => {
        'working': working,
        'tested': tested,
        'sourcesOk': sourcesOk,
        'sourcesTotal': sourcesTotal,
        'candidates': candidates,
        'timestamp': timestamp.millisecondsSinceEpoch,
      };

  factory FreeSyncSummary.fromJson(Map<String, dynamic> json) =>
      FreeSyncSummary(
        working: (json['working'] as num?)?.toInt() ?? 0,
        tested: (json['tested'] as num?)?.toInt() ?? 0,
        sourcesOk: (json['sourcesOk'] as num?)?.toInt() ?? 0,
        sourcesTotal: (json['sourcesTotal'] as num?)?.toInt() ?? 0,
        candidates: (json['candidates'] as num?)?.toInt() ?? 0,
        timestamp: DateTime.fromMillisecondsSinceEpoch(
          (json['timestamp'] as num?)?.toInt() ?? 0,
        ),
      );
}

class FreeSyncOutcome {
  const FreeSyncOutcome({
    required this.success,
    required this.message,
    this.cancelled = false,
    this.working = 0,
    this.tested = 0,
    this.sourcesOk = 0,
    this.sourcesTotal = 0,
  });

  final bool success;
  final bool cancelled;
  final String message;
  final int working;
  final int tested;
  final int sourcesOk;
  final int sourcesTotal;
}

/// Config links and subscription URLs extracted from text shared into SV VPN
/// (for example a Telegram post forwarded through Android's share sheet).
class SharedImportContent {
  const SharedImportContent({
    required this.configLinks,
    required this.subscriptionUrls,
  });

  final List<String> configLinks;
  final List<String> subscriptionUrls;

  bool get isEmpty => configLinks.isEmpty && subscriptionUrls.isEmpty;
  int get total => configLinks.length + subscriptionUrls.length;
}

/// Fetches public proxy configs (collected from Telegram channels by public
/// aggregators), tests every candidate with a real HTTP request through the
/// proxy and keeps only the fastest working ones in a dedicated group.
class FreeConfigsService extends ChangeNotifier {
  FreeConfigsService({
    required this.openvpn,
    required this.onServersChanged,
  });

  /// Marker stored in [SingBoxServerConfig.subscriptionId] for configs managed
  /// by this service (it is not a real subscription).
  static const subscriptionId = 'free-telegram';

  static const _prefsLastSync = 'free_configs_last_sync_ms';
  static const _prefsLastAttempt = 'free_configs_last_attempt_ms';
  static const _prefsSummary = 'free_configs_summary';
  static const _prefsAuto = 'free_configs_auto';
  static const _prefsTelegramChannels = 'free_configs_telegram_channels';

  /// Public channels that are always read when syncing (without an account).
  static const builtinTelegramChannels = <String>[
    'Farah_VPN',
    'ConfigsHUB',
    'GalaxyMVPN',
  ];

  static const syncInterval = Duration(hours: 24);
  static const _retryDelay = Duration(minutes: 30);
  static const maxCandidates = 96;
  static const targetWorking = 20;
  static const maxKeep = 20;

  /// Bundled snapshot of Shadowmere's active Outline (ss://) proxies, used as an
  /// offline/Iran fallback when the live API cannot be reached.
  static const shadowmereSeedAsset = 'assets/free/shadowmere_seed.json';

  /// Bundled snapshot of Amnezia's public WireGuard and AmneziaWG configs
  /// (parsed with the sing-box-lx core that is linked into the app).
  static const amneziaSeedAsset = 'assets/free/amnezia_seed.json';

  final OpenVpnController openvpn;
  final VoidCallback onServersChanged;
  final _singBox = SingBox.instance;
  final _random = Random();

  /// Public sources. Most are GitHub repositories whose workflows scrape
  /// Telegram channels every few minutes; the Telegram entries fetch a few
  /// public channels directly (with an RSS bridge fallback) when reachable.
  static final sources = <FreeConfigSource>[
    // Outline / Shadowsocks keys from Shadowmere. The live API is filtered
    // inside Iran, so a bundled snapshot of 186 active ss:// keys is also
    // offered as its own offline source and gets its own round-robin slots.
    FreeConfigSource(
      id: 'shadowmere',
      title: 'Outline / Shadowmere (API زنده)',
      shortTitle: 'Outline',
      urls: [
        for (var page = 1; page <= 4; page++)
          'https://shadowmere.xyz/api/proxies/?is_active=true&page=$page',
      ],
      asset: shadowmereSeedAsset,
      aggregateUrls: true,
      maxBytes: 96 * 1024,
      optional: true,
    ),
    FreeConfigSource(
      id: 'shadowmere-seed',
      title: 'Outline / Shadowmere (کلیدهای آفلاین)',
      shortTitle: 'Outline',
      asset: shadowmereSeedAsset,
      optional: true,
    ),
    // Amnezia's public seed of WireGuard/AmneziaWG configs (wireguard and
    // AmneziaWG `.conf` text). Bundled offline, parsed with sing-box-lx and
    // tested like every other free config.
    FreeConfigSource(
      id: 'amnezia-seed',
      title: 'Amnezia (کانفیگ‌های عمومی WireGuard)',
      shortTitle: 'Amnezia',
      asset: amneziaSeedAsset,
      optional: true,
    ),
    // Mahsa NG's public subscription files (mahsanet/MahsaFreeConfig). Each
    // file is a base64 subscription; MCI and MTN have separate pools.
    for (final operator in ['mci', 'mtn'])
      for (var i = 1; i <= 4; i++)
        FreeConfigSource(
          id: 'mahsa-$operator-$i',
          title: 'Mahsa NG — ${operator.toUpperCase()} (ساب $i)',
          shortTitle: 'Mahsa NG',
          urls: [
            'https://raw.githubusercontent.com/mahsanet/MahsaFreeConfig/main/$operator/sub_$i.txt',
            'https://cdn.jsdelivr.net/gh/mahsanet/MahsaFreeConfig@main/$operator/sub_$i.txt',
          ],
          maxBytes: 64 * 1024,
        ),
    // OpenRay's tested Shadowsocks (Outline-compatible) pool.
    FreeConfigSource(
      id: 'openray-ss',
      title: 'OpenRay (Outline/SS)',
      shortTitle: 'OpenRay',
      urls: [
        'https://raw.githubusercontent.com/sakha1370/OpenRay/main/output/kind/ss.txt',
        'https://cdn.jsdelivr.net/gh/sakha1370/OpenRay@main/output/kind/ss.txt',
      ],
      maxBytes: 128 * 1024,
    ),
    // Extra public aggregators also used by MLM VPN's free-config engine.
    FreeConfigSource(
      id: 'v2rayroot-vless',
      title: 'V2RayRoot (VLESS)',
      shortTitle: 'V2RayRoot',
      urls: [
        'https://raw.githubusercontent.com/V2RayRoot/V2RayConfig/refs/heads/main/Config/vless.txt',
        'https://cdn.jsdelivr.net/gh/V2RayRoot/V2RayConfig@main/Config/vless.txt',
      ],
      maxBytes: 128 * 1024,
      optional: true,
    ),
    FreeConfigSource(
      id: 'multi-proxy-tested',
      title: 'Multi-Proxy Config Fetcher (تست‌شده)',
      shortTitle: 'MultiProxy',
      urls: [
        'https://raw.githubusercontent.com/4n0nymou3/multi-proxy-config-fetcher/refs/heads/main/configs/proxy_configs_tested.txt',
        'https://cdn.jsdelivr.net/gh/4n0nymou3/multi-proxy-config-fetcher@main/configs/proxy_configs_tested.txt',
      ],
      maxBytes: 256 * 1024,
      optional: true,
    ),
    FreeConfigSource(
      id: 'kingo-vpn',
      title: 'Kingo VPN',
      shortTitle: 'Kingo',
      urls: [
        'https://raw.githubusercontent.com/kingowow/Kingo-vpn/refs/heads/main/server/KingoVpn.txt',
        'https://cdn.jsdelivr.net/gh/kingowow/Kingo-vpn@main/server/KingoVpn.txt',
      ],
      maxBytes: 256 * 1024,
      optional: true,
    ),
    FreeConfigSource(
      id: 'bahemmat-tested',
      title: 'V2ray-Collector (تست‌شده)',
      shortTitle: 'V2ray-Collector',
      urls: [
        'https://raw.githubusercontent.com/MohammadBahemmat/V2ray-Collector/main/Tested.txt',
        'https://cdn.jsdelivr.net/gh/MohammadBahemmat/V2ray-Collector@main/Tested.txt',
        'https://fastly.jsdelivr.net/gh/MohammadBahemmat/V2ray-Collector@main/Tested.txt',
      ],
    ),
    FreeConfigSource(
      id: 'bahemmat-all',
      title: 'V2ray-Collector (تلگرام و گیت‌هاب)',
      shortTitle: 'V2ray-Collector',
      urls: [
        'https://raw.githubusercontent.com/MohammadBahemmat/V2ray-Collector/main/all_servers.txt',
        'https://cdn.jsdelivr.net/gh/MohammadBahemmat/V2ray-Collector@main/all_servers.txt',
        'https://fastly.jsdelivr.net/gh/MohammadBahemmat/V2ray-Collector@main/all_servers.txt',
      ],
      maxBytes: 300 * 1024,
    ),
    FreeConfigSource(
      id: 'radikal-fast',
      title: 'Free-v2ray-Configs (کانال Raydikalx)',
      shortTitle: 'Radikal',
      urls: [
        'https://raw.githubusercontent.com/0xRadikal/Free-v2ray-Configs/main/fast/configs.txt',
        'https://cdn.jsdelivr.net/gh/0xRadikal/Free-v2ray-Configs@main/fast/configs.txt',
        'https://fastly.jsdelivr.net/gh/0xRadikal/Free-v2ray-Configs@main/fast/configs.txt',
      ],
      maxBytes: 220 * 1024,
    ),
    FreeConfigSource(
      id: 'tgconfex',
      title: 'TGConfeX (جمع‌آور کانال‌های تلگرامی)',
      shortTitle: 'TGConfeX',
      urls: [
        'https://raw.githubusercontent.com/fifthidea/TGConfeX/main/sub/decoded-plaintext.txt',
        'https://cdn.jsdelivr.net/gh/fifthidea/TGConfeX@main/sub/decoded-plaintext.txt',
        'https://fastly.jsdelivr.net/gh/fifthidea/TGConfeX@main/sub/decoded-plaintext.txt',
      ],
      maxBytes: 160 * 1024,
    ),
    FreeConfigSource(
      id: 'idolvpn',
      title: 'Automate-V2ray-Config-Collector',
      shortTitle: 'IdolVPN',
      urls: [
        'https://raw.githubusercontent.com/Idolvpn/Automate-V2ray-Config-Collector/main/configs/mix_sub.txt',
        'https://cdn.jsdelivr.net/gh/Idolvpn/Automate-V2ray-Config-Collector@main/configs/mix_sub.txt',
        'https://fastly.jsdelivr.net/gh/Idolvpn/Automate-V2ray-Config-Collector@main/configs/mix_sub.txt',
      ],
      maxBytes: 64 * 1024,
    ),
    FreeConfigSource(
      id: 'mahdibland-eternity',
      title: 'V2RayAggregator (Eternity)',
      shortTitle: 'Eternity',
      urls: [
        'https://raw.githubusercontent.com/mahdibland/V2RayAggregator/master/Eternity',
        'https://cdn.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/Eternity',
        'https://fastly.jsdelivr.net/gh/mahdibland/V2RayAggregator@master/Eternity',
      ],
      maxBytes: 128 * 1024,
    ),
    FreeConfigSource(
      id: 'pawdroid',
      title: 'Free-servers',
      shortTitle: 'Pawdroid',
      urls: [
        'https://raw.githubusercontent.com/Pawdroid/Free-servers/main/sub',
        'https://cdn.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub',
        'https://fastly.jsdelivr.net/gh/Pawdroid/Free-servers@main/sub',
      ],
      maxBytes: 64 * 1024,
    ),
    FreeConfigSource(
      id: 'mfuu',
      title: 'mfuu/v2ray',
      shortTitle: 'mfuu',
      urls: [
        'https://raw.githubusercontent.com/mfuu/v2ray/master/sub',
        'https://cdn.jsdelivr.net/gh/mfuu/v2ray@master/sub',
        'https://fastly.jsdelivr.net/gh/mfuu/v2ray@master/sub',
      ],
      maxBytes: 128 * 1024,
    ),
    FreeConfigSource(
      id: 'aliilapro',
      title: 'v2rayNG-Config',
      shortTitle: 'v2rayNG',
      urls: [
        'https://raw.githubusercontent.com/ALIILAPRO/v2rayNG-Config/main/server.txt',
        'https://cdn.jsdelivr.net/gh/ALIILAPRO/v2rayNG-Config@main/server.txt',
        'https://fastly.jsdelivr.net/gh/ALIILAPRO/v2rayNG-Config@main/server.txt',
      ],
      maxBytes: 180 * 1024,
    ),
    FreeConfigSource(
      id: 'tg-farah',
      title: 'تلگرام: Farah_VPN',
      shortTitle: 'تلگرام',
      urls: _telegramUrls('Farah_VPN'),
      maxBytes: 200 * 1024,
      telegram: true,
      optional: true,
    ),
    FreeConfigSource(
      id: 'tg-configshub',
      title: 'تلگرام: ConfigsHUB',
      shortTitle: 'تلگرام',
      urls: _telegramUrls('ConfigsHUB'),
      maxBytes: 200 * 1024,
      telegram: true,
      optional: true,
    ),
    FreeConfigSource(
      id: 'tg-galaxy',
      title: 'تلگرام: GalaxyMVPN',
      shortTitle: 'تلگرام',
      urls: _telegramUrls('GalaxyMVPN'),
      maxBytes: 200 * 1024,
      telegram: true,
      optional: true,
    ),
  ];

  /// Public preview of a channel plus an RSS bridge fallback. `t.me` itself is
  /// filtered in Iran, so the second URL gives the fetch another chance when
  /// the RSS bridge is reachable.
  static List<String> _telegramUrls(String channel) => [
        'https://t.me/s/$channel',
        'https://tg.i-c-a.su/rss/$channel',
      ];

  SharedPreferences? _prefs;
  StreamSubscription<SingBoxConnectionState>? _stateSub;
  StreamSubscription<SingBoxPingResult>? _pingSub;
  Completer<void>? _testCompleter;
  final Set<HttpClient> _activeClients = {};

  bool _running = false;
  bool _cancelled = false;
  bool _autoEnabled = true;
  FreeSyncPhase _phase = FreeSyncPhase.idle;
  int _tested = 0;
  int _total = 0;
  int _working = 0;
  int _sourcesDone = 0;
  int _sourcesTotal = sources.length;
  DateTime? _lastSync;
  DateTime? _lastAttempt;
  FreeSyncSummary? _summary;
  String? _error;
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  List<String> _telegramChannels = [];
  List<String> _failedTelegramChannels = [];

  bool get syncing => _running;
  bool get autoEnabled => _autoEnabled;
  FreeSyncPhase get phase => _phase;
  int get tested => _tested;
  int get total => _total;
  int get working => _working;
  int get sourcesDone => _sourcesDone;
  int get sourcesTotal => _sourcesTotal;
  DateTime? get lastSync => _lastSync;
  DateTime? get lastAttempt => _lastAttempt;
  FreeSyncSummary? get summary => _summary;
  String? get error => _error;

  /// User-added public Telegram channels (usernames without `@`).
  List<String> get telegramChannels => List.unmodifiable(_telegramChannels);

  /// User-added channels that could not be fetched during the last sync.
  List<String> get failedTelegramChannels =>
      List.unmodifiable(_failedTelegramChannels);

  List<FreeConfigSource> get _activeSources => [
        ...sources,
        for (final channel in _telegramChannels)
          FreeConfigSource(
            id: 'tg-custom-${channel.toLowerCase()}',
            title: 'تلگرام: @$channel',
            urls: _telegramUrls(channel),
            maxBytes: 220 * 1024,
            telegram: true,
            optional: true,
          ),
      ];

  /// Normalizes a public channel username or link to its bare username.
  /// Returns null for private invite links or invalid input.
  static String? normalizeTelegramChannel(String raw) {
    var value = raw.trim();
    if (value.isEmpty) return null;
    value = value.replaceAll(RegExp(r'^https?://', caseSensitive: false), '');
    value = value.replaceAll(RegExp(r'^www\.', caseSensitive: false), '');
    value = value.replaceAll(
      RegExp(r'^(t|telegram)\.me/', caseSensitive: false),
      '',
    );
    value = value.replaceAll(RegExp(r'^s/', caseSensitive: false), '');
    value = value.replaceAll(RegExp(r'[?#].*$'), '');
    value = value.replaceAll(RegExp(r'/+$'), '');
    if (value.startsWith('@')) value = value.substring(1);
    value = value.trim();
    if (value.contains('/')) return null;
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9_]{3,31}$').hasMatch(value)) return null;
    return value;
  }

  Future<String?> addTelegramChannel(String raw) async {
    if (_running) return 'اول صبر کن بروزرسانی فعلی تمام شود.';
    final channel = normalizeTelegramChannel(raw);
    if (channel == null) {
      return 'آیدی کانال درست نیست. یک آیدی عمومی مثل @MyChannel یا https://t.me/MyChannel وارد کن.';
    }
    final lower = channel.toLowerCase();
    final exists = builtinTelegramChannels.any((c) => c.toLowerCase() == lower) ||
        _telegramChannels.any((c) => c.toLowerCase() == lower);
    if (exists) return 'این کانال از قبل در فهرست است.';
    _telegramChannels = [..._telegramChannels, channel];
    await _saveTelegramChannels();
    notifyListeners();
    return null;
  }

  Future<void> removeTelegramChannel(String channel) async {
    if (_running) return;
    final lower = channel.toLowerCase();
    final next = _telegramChannels
        .where((c) => c.toLowerCase() != lower)
        .toList(growable: false);
    if (next.length == _telegramChannels.length) return;
    _telegramChannels = next;
    _failedTelegramChannels =
        _failedTelegramChannels.where((c) => c.toLowerCase() != lower).toList();
    await _saveTelegramChannels();
    notifyListeners();
  }

  Future<void> _saveTelegramChannels() async {
    try {
      await _prefs?.setStringList(_prefsTelegramChannels, _telegramChannels);
    } catch (_) {}
  }

  /// Set by [AppState]: true while an embedded WARP/Psiphon/Tor core is
  /// starting, connected or stopping.
  bool Function()? isBusy;

  bool get _vpnIdle =>
      _singBox.state.status == SingBoxConnectionStatus.disconnected &&
      !openvpn.isActive &&
      !(isBusy?.call() ?? false);

  /// Loads persisted metadata and starts watching the VPN state so a due sync
  /// runs as soon as no tunnel is active.
  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      final lastSyncMs = prefs.getInt(_prefsLastSync);
      if (lastSyncMs != null && lastSyncMs > 0) {
        _lastSync = DateTime.fromMillisecondsSinceEpoch(lastSyncMs);
      }
      final lastAttemptMs = prefs.getInt(_prefsLastAttempt);
      if (lastAttemptMs != null && lastAttemptMs > 0) {
        _lastAttempt = DateTime.fromMillisecondsSinceEpoch(lastAttemptMs);
      }
      _autoEnabled = prefs.getBool(_prefsAuto) ?? true;
      final savedChannels = prefs.getStringList(_prefsTelegramChannels);
      if (savedChannels != null) {
        final seen = <String>{};
        final restored = <String>[];
        for (final raw in savedChannels) {
          final channel = normalizeTelegramChannel(raw);
          if (channel == null) continue;
          if (!seen.add(channel.toLowerCase())) continue;
          restored.add(channel);
        }
        _telegramChannels = restored;
      }
      _sourcesTotal = _activeSources.length;
      final summaryJson = prefs.getString(_prefsSummary);
      if (summaryJson != null && summaryJson.isNotEmpty) {
        final decoded = jsonDecode(summaryJson);
        if (decoded is Map<String, dynamic>) {
          _summary = FreeSyncSummary.fromJson(decoded);
        }
      }
    } catch (_) {
      // Persistence is best-effort; the feature still works without it.
    }
    try {
      _stateSub = _singBox.watchConnectionState().listen(_onConnectionState);
    } catch (_) {
      // The sing-box core failed to initialize; the app shows the init error
      // screen in that case, so this service stays idle instead of throwing.
    }
    openvpn.addListener(_onOpenVpnChanged);
    notifyListeners();
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    _pingSub?.cancel();
    openvpn.removeListener(_onOpenVpnChanged);
    super.dispose();
  }

  void _onConnectionState(SingBoxConnectionState state) {
    if (state.status != SingBoxConnectionStatus.disconnected) {
      if (_running) cancelForConnection();
    } else {
      _maybeAutoSync();
    }
  }

  void _onOpenVpnChanged() {
    if (openvpn.isActive) {
      if (_running) cancelForConnection();
    } else {
      _maybeAutoSync();
    }
  }

  void _maybeAutoSync() {
    if (!_autoEnabled || _running || !_vpnIdle) return;
    final now = DateTime.now();
    if (_lastSync != null && now.difference(_lastSync!) < syncInterval) return;
    if (_lastAttempt != null && now.difference(_lastAttempt!) < _retryDelay) {
      return;
    }
    unawaited(syncNow(auto: true));
  }

  /// Runs the daily sync when it is due and no VPN is active.
  Future<void> syncIfDue() async {
    if (!_autoEnabled || _running || !_vpnIdle) return;
    final now = DateTime.now();
    if (_lastSync != null && now.difference(_lastSync!) < syncInterval) return;
    if (_lastAttempt != null && now.difference(_lastAttempt!) < _retryDelay) {
      return;
    }
    await syncNow(auto: true);
  }

  /// Fetches and parses the public sources without touching sing-box state.
  /// Only used by diagnostics/tests that have real internet access.
  @visibleForTesting
  Future<List<SingBoxServerConfig>> debugFetchAndParse() async {
    final results = await _fetchAll();
    return [for (final c in _parseSources(results)) c.config];
  }

  /// Cancels a running sync without touching the stored configs. Called before
  /// the user starts a VPN connection so the probe core does not compete with
  /// the tunnel.
  void cancelForConnection() {
    if (!_running) return;
    _cancelled = true;
    for (final client in _activeClients.toList()) {
      try {
        client.close(force: true);
      } catch (_) {}
    }
    _activeClients.clear();
    _pingSub?.cancel();
    final completer = _testCompleter;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  Future<void> setAutoEnabled(bool value) async {
    if (_autoEnabled == value) return;
    _autoEnabled = value;
    notifyListeners();
    try {
      await _prefs?.setBool(_prefsAuto, value);
    } catch (_) {}
    if (value) unawaited(syncIfDue());
  }

  /// Fetches, tests and stores fresh working configs.
  Future<FreeSyncOutcome> syncNow({bool auto = false}) async {
    if (_running) {
      return const FreeSyncOutcome(
        success: false,
        message: 'بروزرسانی همین حالا در حال انجام است.',
      );
    }
    if (!_vpnIdle) {
      const message =
          'برای دریافت و تست کانفیگ‌های رایگان، اول اتصال VPN را قطع کن.';
      if (!auto) {
        _error = message;
        notifyListeners();
      }
      return const FreeSyncOutcome(success: false, message: message);
    }

    _running = true;
    _cancelled = false;
    _error = null;
    _phase = FreeSyncPhase.fetching;
    _tested = 0;
    _total = 0;
    _working = 0;
    _sourcesDone = 0;
    _sourcesTotal = _activeSources.length;
    _failedTelegramChannels = [];
    _lastAttempt = DateTime.now();
    unawaited(_saveMeta());
    notifyListeners();

    try {
      final outcome = await _runSync();
      if (outcome.success) {
        onServersChanged();
      }
      return outcome;
    } catch (e) {
      final message = 'بروزرسانی کانفیگ‌های رایگان ناموفق بود: ${_shortError(e)}';
      _error = message;
      notifyListeners();
      return FreeSyncOutcome(success: false, message: message);
    } finally {
      _running = false;
      _phase = FreeSyncPhase.idle;
      _pingSub = null;
      _testCompleter = null;
      notifyListeners();
    }
  }

  Future<FreeSyncOutcome> _runSync() async {
    final results = await _fetchAll();
    if (_cancelled) {
      return const FreeSyncOutcome(
        success: false,
        cancelled: true,
        message: 'بروزرسانی به‌خاطر اتصال VPN لغو شد.',
      );
    }

    _failedTelegramChannels = [
      for (final r in results)
        if (r.source.id.startsWith('tg-custom-') && !r.ok)
          r.source.title.replaceFirst('تلگرام: @', ''),
    ];
    final sourcesTotal = _sourcesTotal;
    final sourcesOk = results.where((r) => r.ok).length;
    final candidates = _parseSources(results);
    if (candidates.isEmpty) {
      final message = sourcesOk == 0
          ? 'هیچ‌کدام از منابع در دسترس نبودند. اتصال اینترنت را بررسی کن و دوباره تلاش کن.'
          : 'از منابع دریافتی هیچ کانفیگ قابل‌استفاده‌ای استخراج نشد.';
      _error = message;
      await _saveMeta();
      return FreeSyncOutcome(
        success: false,
        message: message,
        sourcesOk: sourcesOk,
        sourcesTotal: sourcesTotal,
      );
    }

    _phase = FreeSyncPhase.testing;
    _total = candidates.length;
    _tested = 0;
    _working = 0;
    notifyListeners();

    final working = await _testCandidates(candidates);
    if (_cancelled) {
      return const FreeSyncOutcome(
        success: false,
        cancelled: true,
        message: 'بروزرسانی به‌خاطر اتصال VPN لغو شد.',
      );
    }

    if (working.isEmpty) {
      const message =
          'هیچ‌کدام از کانفیگ‌های دریافت‌شده در تست واقعی جواب ندادند؛ کانفیگ‌های قبلی حفظ شدند.';
      _error = message;
      await _saveMeta();
      return FreeSyncOutcome(
        success: false,
        message: message,
        tested: _tested,
        sourcesOk: sourcesOk,
        sourcesTotal: sourcesTotal,
      );
    }

    _phase = FreeSyncPhase.saving;
    notifyListeners();

    final kept = working.take(maxKeep).toList();
    final newConfigs = <SingBoxServerConfig>[
      for (final item in kept)
        item.candidate.config.copyWith(
          name: [
            'رایگان',
            if (item.candidate.sourceTitle != null) item.candidate.sourceTitle!,
            protocolLabel(item.candidate.config.protocol),
            '${item.ping}ms',
          ].join(' | '),
        ),
    ];

    final activeBefore = await _singBox.getActiveServerConfig();
    final existing = await _singBox.getServerConfigs();
    final existingFree = <String, SingBoxServerConfig>{
      for (final s in existing)
        if (s.subscriptionId == subscriptionId) s.id: s,
    };
    final newIds = newConfigs.map((c) => c.id).toSet();
    for (final config in newConfigs) {
      if (existingFree.containsKey(config.id)) {
        await _singBox.updateServerConfig(config);
      } else {
        await _singBox.addServerConfig(config);
      }
    }
    for (final old in existingFree.values) {
      if (!newIds.contains(old.id)) {
        await _singBox.removeServerConfig(old.id);
      }
    }

    // Keep the user's active server if it survived; if the active free config
    // died, switch to the fastest new one. If nothing was selected yet, select
    // the fastest free config so the connect button works right away.
    if (activeBefore != null && activeBefore.subscriptionId == subscriptionId) {
      if (!newIds.contains(activeBefore.id)) {
        await _singBox.setActiveServerConfig(newConfigs.first.id);
      }
    } else if (activeBefore == null) {
      await _singBox.setActiveServerConfig(newConfigs.first.id);
    }

    final now = DateTime.now();
    _lastSync = now;
    _lastAttempt = now;
    _summary = FreeSyncSummary(
      working: newConfigs.length,
      tested: _tested,
      sourcesOk: sourcesOk,
      sourcesTotal: sourcesTotal,
      candidates: candidates.length,
      timestamp: now,
    );
    _error = null;
    await _saveMeta();
    notifyListeners();

    return FreeSyncOutcome(
      success: true,
      message:
          '${newConfigs.length} کانفیگ سالم ذخیره شد (از ${candidates.length} کاندید و $sourcesOk منبع).',
      working: newConfigs.length,
      tested: _tested,
      sourcesOk: sourcesOk,
      sourcesTotal: sourcesTotal,
    );
  }

  /// Removes all configs managed by this service.
  Future<void> clear() async {
    if (_running) return;
    try {
      final active = await _singBox.getActiveServerConfig();
      await _singBox.clearServerConfigs(subscriptionId: subscriptionId);
      if (active != null && active.subscriptionId == subscriptionId) {
        final remaining = await _singBox.getServerConfigs();
        await _singBox.setActiveServerConfig(
          remaining.isEmpty ? null : remaining.first.id,
        );
      }
      _summary = null;
      _error = null;
      try {
        await _prefs?.remove(_prefsSummary);
      } catch (_) {}
      notifyListeners();
      onServersChanged();
    } catch (e) {
      _error = 'حذف کانفیگ‌های رایگان ناموفق بود: ${_shortError(e)}';
      notifyListeners();
    }
  }

  Future<void> _saveMeta() async {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      if (_lastSync != null) {
        await prefs.setInt(_prefsLastSync, _lastSync!.millisecondsSinceEpoch);
      }
      if (_lastAttempt != null) {
        await prefs.setInt(
          _prefsLastAttempt,
          _lastAttempt!.millisecondsSinceEpoch,
        );
      }
      final summary = _summary;
      if (summary != null) {
        await prefs.setString(_prefsSummary, jsonEncode(summary.toJson()));
      }
    } catch (_) {}
  }

  void _throttledNotify() {
    final now = DateTime.now();
    if (now.difference(_lastNotify) < const Duration(milliseconds: 120)) return;
    _lastNotify = now;
    notifyListeners();
  }

  Future<List<_SourceResult>> _fetchAll() async {
    final results = <_SourceResult>[];
    var done = 0;
    await Future.wait(
      _activeSources.map((source) async {
        final result = await _fetchSource(source);
        results.add(result);
        done++;
        _sourcesDone = done;
        if (!_cancelled) _throttledNotify();
      }),
    );
    return results;
  }

  /// Expands the GitHub raw URLs of a source with public mirrors. In Iran
  /// raw.githubusercontent.com and jsDelivr are often filtered, while
  /// gh-proxy / ghproxy / Statically / raw.githack frequently get through.
  /// Mirrors are tried right after the primary raw URL, before the jsDelivr
  /// fallbacks that are already listed in [FreeConfigSource.urls].
  static Iterable<String> _candidateUrls(FreeConfigSource source) sync* {
    if (source.telegram) {
      yield* source.urls;
      return;
    }
    final rawUrls = <String>[];
    final otherUrls = <String>[];
    for (final url in source.urls) {
      if (Uri.tryParse(url)?.host == 'raw.githubusercontent.com') {
        rawUrls.add(url);
      } else {
        otherUrls.add(url);
      }
    }
    yield* rawUrls;
    for (final url in rawUrls) {
      final uri = Uri.parse(url);
      yield 'https://gh-proxy.com/$url';
      yield 'https://ghproxy.net/$url';
      final parts = uri.path.split('/').where((p) => p.isNotEmpty).toList();
      if (parts.length >= 4) {
        final owner = parts[0];
        final repo = parts[1];
        var branchIndex = 2;
        // GitHub raw URLs may spell the ref as `refs/heads/<branch>`.
        if (parts.length >= 6 &&
            parts[2] == 'refs' &&
            parts[3] == 'heads') {
          branchIndex = 4;
        }
        if (parts.length > branchIndex + 1) {
          final branch = parts[branchIndex];
          final file = parts.sublist(branchIndex + 1).join('/');
          yield 'https://cdn.statically.io/gh/$owner/$repo/$branch/$file';
          yield 'https://raw.githack.com/$owner/$repo/$branch/$file';
        }
      }
    }
    yield* otherUrls;
  }

  Future<_SourceResult> _fetchSource(FreeConfigSource source) async {
    if (source.aggregateUrls) return _fetchAggregate(source);
    Object? lastError;
    for (final url in _candidateUrls(source)) {
      if (_cancelled) return _SourceResult(source, error: 'cancelled');
      try {
        final res = await _fetchUrl(
          url,
          maxBytes: source.maxBytes,
          timeout: Duration(seconds: source.telegram ? 7 : 11),
        );
        if (_cancelled) return _SourceResult(source, error: 'cancelled');
        if (res.text.trim().isEmpty) {
          throw const HttpException('پاسخ خالی بود');
        }
        return _SourceResult(source, text: res.text, truncated: res.truncated);
      } catch (e) {
        if (_cancelled) return _SourceResult(source, error: 'cancelled');
        lastError = e;
      }
    }
    final assetText = await _loadAsset(source.asset);
    if (assetText != null && assetText.trim().isNotEmpty) {
      return _SourceResult(source, text: assetText);
    }
    return _SourceResult(source, error: _shortError(lastError));
  }

  /// Fetches every URL of a paginated API source concurrently and combines
  /// whatever succeeded, plus the bundled asset fallback when present.
  Future<_SourceResult> _fetchAggregate(FreeConfigSource source) async {
    final bodies = <String>[];
    Object? lastError;
    var anyTruncated = false;
    if (source.urls.isNotEmpty) {
      await Future.wait(source.urls.map((url) async {
        if (_cancelled) return;
        try {
          final res = await _fetchUrl(
            url,
            maxBytes: source.maxBytes,
            timeout: const Duration(seconds: 9),
          );
          if (_cancelled) return;
          if (res.text.trim().isNotEmpty) {
            bodies.add(res.text);
            anyTruncated = anyTruncated || res.truncated;
          }
        } catch (e) {
          lastError = e;
        }
      }));
    }
    if (_cancelled) return _SourceResult(source, error: 'cancelled');
    final assetText = await _loadAsset(source.asset);
    if (assetText != null && assetText.trim().isNotEmpty) {
      bodies.add(assetText);
    }
    if (bodies.isEmpty) {
      return _SourceResult(source, error: _shortError(lastError));
    }
    return _SourceResult(
      source,
      text: bodies.join('\n'),
      truncated: anyTruncated && source.urls.isNotEmpty && bodies.length == 1,
    );
  }

  Future<String?> _loadAsset(String? asset) async {
    if (asset == null || asset.isEmpty) return null;
    try {
      return await rootBundle.loadString(asset);
    } catch (_) {
      return null;
    }
  }

  Future<_FetchResult> _fetchUrl(
    String url, {
    required int maxBytes,
    required Duration timeout,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..userAgent = 'SVVPN/1.6 (Android)';
    _activeClients.add(client);
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      final response = await request.close().timeout(timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        try {
          await response.drain<void>();
        } catch (_) {}
        throw HttpException('HTTP ${response.statusCode}');
      }
      final bytes = <int>[];
      var truncated = false;
      await for (final chunk in response.timeout(timeout)) {
        if (_cancelled) throw const HttpException('cancelled');
        final remaining = maxBytes - bytes.length;
        if (chunk.length > remaining) {
          if (remaining > 0) bytes.addAll(chunk.sublist(0, remaining));
          truncated = true;
          break;
        }
        bytes.addAll(chunk);
      }
      var text = utf8.decode(bytes, allowMalformed: true);
      if (truncated) {
        // Drop the partial last line so a cut link is never parsed as valid.
        final lastBreak = text.lastIndexOf('\n');
        if (lastBreak > 0) text = text.substring(0, lastBreak);
      }
      return _FetchResult(text, truncated: truncated);
    } finally {
      _activeClients.remove(client);
      client.close(force: true);
    }
  }

  List<_Candidate> _parseSources(List<_SourceResult> results) {
    final seenLinks = <String>{};
    final seenEndpoints = <String>{};
    final perSource = <List<_Candidate>>[];

    for (final result in results) {
      final text = result.text;
      if (text == null) continue;
      final raw = _unescapeHtml(text);
      var links = _extractLinks(raw);
      if (links.isEmpty && !result.truncated) {
        final decoded = _decodeBase64Loose(raw);
        if (decoded != null) {
          links = _extractLinks(_unescapeHtml(decoded));
          if (links.isEmpty) {
            final decodedAgain = _decodeBase64Loose(decoded);
            if (decodedAgain != null) {
              links = _extractLinks(_unescapeHtml(decodedAgain));
            }
          }
        }
      }
      final list = <_Candidate>[];
      for (final link in links) {
        final key = _linkKey(link);
        if (key.isEmpty || !seenLinks.add(key)) continue;
        final outbound = SingBoxShareLink.tryParse(link);
        if (outbound == null) continue;
        final server = outbound.server;
        final port = outbound.serverPort;
        if (server == null || server.isEmpty || port == null || port <= 0) {
          continue;
        }
        if (!seenEndpoints.add(_endpointKey(outbound))) continue;
        final config = SingBoxServerConfig.fromOutbound(
          outbound.json,
          id: 'free-${_stableHash(key)}',
          name: 'رایگان | ${protocolLabel(outbound.type)}',
          link: link,
          subscriptionId: subscriptionId,
        );
        list.add(
          _Candidate(
            config: config,
            link: link,
            sourceId: result.source.id,
            sourceTitle: result.source.shortTitle,
            protocol: outbound.type,
          ),
        );
      }
      if (result.source.id == 'amnezia-seed' && !result.truncated) {
        for (final entry in _parseAmneziaSeedEntries(raw)) {
          final key =
              'amnezia:${entry.id.isEmpty ? _stableHash(entry.conf) : entry.id}';
          if (!seenLinks.add(key)) continue;
          final SingBoxOutbound outbound;
          try {
            outbound = SingBoxShareLink.parseWireGuardConfig(
              entry.conf,
              tag: entry.name.isEmpty ? null : entry.name,
              core: SingBoxCore.lx,
            );
          } on FormatException {
            continue;
          }
          final server = outbound.server;
          final port = outbound.serverPort;
          if (server == null || server.isEmpty || port == null || port <= 0) {
            continue;
          }
          if (!seenEndpoints.add(_endpointKey(outbound))) continue;
          String? link;
          try {
            link = outbound.toLink();
          } catch (_) {
            link = null;
          }
          final config = SingBoxServerConfig.fromOutbound(
            outbound.json,
            id: 'free-${_stableHash(key)}',
            name: 'رایگان | ${protocolLabel(outbound.type)}',
            link: link,
            subscriptionId: subscriptionId,
          );
          list.add(
            _Candidate(
              config: config,
              link: link ?? '',
              sourceId: result.source.id,
              sourceTitle: result.source.shortTitle,
              protocol: outbound.type,
            ),
          );
        }
      }
      if (list.isNotEmpty) {
        list.shuffle(_random);
        perSource.add(list);
      }
    }

    // Round-robin across sources so one huge file cannot fill every slot.
    final picked = <_Candidate>[];
    var index = 0;
    while (picked.length < maxCandidates) {
      var added = false;
      for (final list in perSource) {
        if (index < list.length) {
          picked.add(list[index]);
          added = true;
          if (picked.length >= maxCandidates) break;
        }
      }
      if (!added) break;
      index++;
    }
    return picked;
  }

  Future<List<_Working>> _testCandidates(List<_Candidate> candidates) async {
    final byId = {for (final c in candidates) c.config.id: c};
    final working = <_Working>[];
    final completer = Completer<void>();
    _testCompleter = completer;
    var tested = 0;
    var successes = 0;

    late final StreamSubscription<SingBoxPingResult> sub;
    sub = _singBox
        .pingServers(
          candidates.map((c) => c.config),
          method: SingBoxPingMethod.proxyHead,
          concurrency: 8,
          timeout: const Duration(seconds: 4),
        )
        .listen(
          (result) {
            tested++;
            final id = result.serverId;
            if (result.success && id != null) {
              final candidate = byId[id];
              if (candidate != null) {
                working.add(
                  _Working(candidate, result.ping > 0 ? result.ping : 1),
                );
                successes++;
              }
            }
            _tested = tested;
            _working = successes;
            _throttledNotify();
            if (successes >= targetWorking && !completer.isCompleted) {
              sub.cancel();
              completer.complete();
            }
          },
          onError: (Object error, StackTrace stack) {
            if (!completer.isCompleted) completer.completeError(error, stack);
          },
          onDone: () {
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );
    _pingSub = sub;
    try {
      await completer.future;
    } finally {
      _pingSub = null;
      _testCompleter = null;
      await sub.cancel();
    }
    working.sort((a, b) => a.ping.compareTo(b.ping));
    return working;
  }

  static final _linkPattern = RegExp(
    r'''(?:vless|vmess|trojan|ss|hysteria2|hy2|hysteria|tuic|anytls|wireguard|wg|socks5|socks|tt)://[^\s<>"'`\\]+''',
    caseSensitive: false,
  );

  static final _httpUrlPattern = RegExp(
    r'''https?://[^\s<>"'`\\]+''',
    caseSensitive: false,
  );

  static const _telegramHosts = <String>{
    't.me',
    'www.t.me',
    'telegram.me',
    'www.telegram.me',
    'telegram.dog',
    'www.telegram.dog',
    'telesco.pe',
  };

  static List<String> _extractLinks(String text) {
    final links = <String>[];
    for (final match in _linkPattern.allMatches(text)) {
      var link = match.group(0)!;
      while (link.isNotEmpty && '.,;)]}'.contains(link[link.length - 1])) {
        link = link.substring(0, link.length - 1);
      }
      if (link.length > 12) links.add(link);
    }
    return links;
  }

  /// Extracts proxy configs and non-Telegram http(s) links (potential
  /// subscription URLs) from text shared into the app, e.g. from Telegram.
  static SharedImportContent parseSharedContent(String raw) {
    final text = _unescapeHtml(raw);
    final configLinks = <String>[];
    final seenConfigs = <String>{};
    for (final link in _extractLinks(text)) {
      final key = _linkKey(link);
      if (key.isEmpty || !seenConfigs.add(key)) continue;
      try {
        if (SingBoxShareLink.tryParse(link) == null) continue;
      } catch (_) {
        continue;
      }
      configLinks.add(link);
    }

    final subscriptionUrls = <String>[];
    final seenUrls = <String>{};
    for (final match in _httpUrlPattern.allMatches(text)) {
      var url = match.group(0)!;
      while (url.isNotEmpty && '.,;)]}!?'.contains(url[url.length - 1])) {
        url = url.substring(0, url.length - 1);
      }
      final uri = Uri.tryParse(url);
      if (uri == null) continue;
      if (!uri.isScheme('http') && !uri.isScheme('https')) continue;
      if (uri.host.isEmpty) continue;
      if (_telegramHosts.contains(uri.host.toLowerCase())) continue;
      if (!seenUrls.add(url)) continue;
      subscriptionUrls.add(url);
      if (subscriptionUrls.length >= 10) break;
    }

    return SharedImportContent(
      configLinks: configLinks,
      subscriptionUrls: subscriptionUrls,
    );
  }

  static String _unescapeHtml(String input) {
    if (!input.contains('&')) return input;
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&#38;', '&')
        .replaceAll('&#x26;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#34;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
  }

  static String? _decodeBase64Loose(String input) {
    var cleaned = input.replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return null;
    final comma = cleaned.indexOf(',');
    if (cleaned.startsWith('data:') && comma > 0) {
      cleaned = cleaned.substring(comma + 1);
    }
    var decoded = _tryBase64(cleaned);
    if (decoded != null) return decoded;

    // Some files mix comments with base64 lines.
    final lines = input
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where(
          (line) =>
              line.isNotEmpty &&
              !line.startsWith('#') &&
              !line.startsWith('//'),
        )
        .join();
    if (lines.isEmpty || lines == cleaned) return null;
    decoded = _tryBase64(lines);
    return decoded;
  }

  static String? _tryBase64(String input) {
    var cleaned = input.replaceAll('-', '+').replaceAll('_', '/');
    final mod = cleaned.length % 4;
    if (mod == 1) return null;
    if (mod > 0) cleaned = cleaned.padRight(cleaned.length + (4 - mod), '=');
    try {
      return utf8.decode(base64Decode(cleaned), allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  /// Extracts the WireGuard / AmneziaWG `.conf` entries from the bundled
  /// Amnezia seed JSON (`{"v":1,"servers":[{"i","k","r","n",...}]}`).
  static List<({String id, String name, String conf})>
      _parseAmneziaSeedEntries(String raw) {
    final entries = <({String id, String name, String conf})>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return entries;
      final servers = decoded['servers'];
      if (servers is! List) return entries;
      for (final item in servers) {
        if (item is! Map) continue;
        final conf = item['r'];
        if (conf is! String ||
            !conf.contains('[Interface]') ||
            !conf.contains('[Peer]')) {
          continue;
        }
        entries.add((
          id: (item['i'] as String?) ?? '',
          name: (item['n'] as String?)?.trim() ?? '',
          conf: conf,
        ));
      }
    } on FormatException {
      return entries;
    }
    return entries;
  }

  static String _linkKey(String link) {
    final hash = link.indexOf('#');
    final base = hash >= 0 ? link.substring(0, hash) : link;
    return base.trim();
  }

  static String _endpointKey(SingBoxOutbound outbound) {
    final json = outbound.json;
    final cred = [
      json['uuid'],
      json['password'],
      json['private_key'],
    ].whereType<Object>().join(':');
    return '${outbound.type}|${outbound.server}|${outbound.serverPort}|$cred';
  }

  static String _stableHash(String input) {
    var hash = 0x811c9dc5;
    for (final unit in utf8.encode(input)) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  static String _shortError(Object? error) {
    if (error == null) return 'خطای نامشخص';
    final text = error.toString().replaceFirst('Exception: ', '').trim();
    if (text.length > 120) return '${text.substring(0, 120)}…';
    return text;
  }
}

class _FetchResult {
  const _FetchResult(this.text, {required this.truncated});

  final String text;
  final bool truncated;
}

class _SourceResult {
  const _SourceResult(this.source, {this.text, this.truncated = false, this.error});

  final FreeConfigSource source;
  final String? text;
  final bool truncated;
  final String? error;

  bool get ok => text != null;
}

class _Candidate {
  const _Candidate({
    required this.config,
    required this.link,
    required this.sourceId,
    required this.protocol,
    this.sourceTitle,
  });

  final SingBoxServerConfig config;
  final String link;
  final String sourceId;
  final String? sourceTitle;
  final String protocol;
}

class _Working {
  const _Working(this.candidate, this.ping);

  final _Candidate candidate;
  final int ping;
}
