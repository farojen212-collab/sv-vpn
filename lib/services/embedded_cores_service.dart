import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sing_box/sing_box.dart';

import 'free_configs_service.dart';
import 'native_bridge.dart';
import 'openvpn_controller.dart';

/// Built-in free cores: Aether (Cloudflare WARP), Psiphon, Tor (Arti),
/// Geph 5 (unmodified official `libgeph.so`, ISC/MPL-2.0), URnetwork (SDK
/// MPL-2.0, wrapper adapted from MLM VPN; original developer: mlmvpn) and
/// Lantern (Radiance backend, GPL-3.0). URnetwork and Lantern are arm64-v8a only.
enum EmbeddedCoreKind { warp, psiphon, tor, geph, urnetwork, lantern }

EmbeddedCoreKind? embeddedKindFromId(String? id) {
  for (final kind in EmbeddedCoreKind.values) {
    if (kind.id == id) return kind;
  }
  return null;
}

extension EmbeddedCoreKindInfo on EmbeddedCoreKind {
  String get id => switch (this) {
        EmbeddedCoreKind.warp => 'warp',
        EmbeddedCoreKind.psiphon => 'psiphon',
        EmbeddedCoreKind.tor => 'tor',
        EmbeddedCoreKind.geph => 'geph',
        EmbeddedCoreKind.urnetwork => 'urnetwork',
        EmbeddedCoreKind.lantern => 'lantern',
      };

  String get shortName => switch (this) {
        EmbeddedCoreKind.warp => 'WARP',
        EmbeddedCoreKind.psiphon => 'Psiphon Turbo',
        EmbeddedCoreKind.tor => 'Tor',
        EmbeddedCoreKind.geph => 'Geph',
        EmbeddedCoreKind.urnetwork => 'URnetwork',
        EmbeddedCoreKind.lantern => 'Lantern',
      };

  String get title => switch (this) {
        EmbeddedCoreKind.warp => 'WARP (کلودفلر)',
        EmbeddedCoreKind.psiphon => 'Psiphon Turbo (سایفون توربو)',
        EmbeddedCoreKind.tor => 'Tor (تور)',
        EmbeddedCoreKind.geph => 'Geph (گف)',
        EmbeddedCoreKind.urnetwork => 'URnetwork',
        EmbeddedCoreKind.lantern => 'Lantern (لانترن)',
      };

  String get homeName => switch (this) {
        EmbeddedCoreKind.warp => 'WARP داخلی',
        EmbeddedCoreKind.psiphon => 'سایفون توربو',
        EmbeddedCoreKind.tor => 'Tor داخلی',
        EmbeddedCoreKind.geph => 'Geph داخلی',
        EmbeddedCoreKind.urnetwork => 'URnetwork داخلی',
        EmbeddedCoreKind.lantern => 'Lantern داخلی',
      };

  String get description => switch (this) {
        EmbeddedCoreKind.warp =>
          'تونل رایگان Cloudflare WARP با هستهٔ Aether 2.5.0؛ بدون حساب و بدون کانفیگ. نردبان حامل‌ها را به‌ترتیب HTTP/3، HTTP/2، HTTP/2+تکه‌تکه و HTTP/2+پروفایل TLS نیمه‌پایتون امتحان می‌کند، حاملی را که روی این شبکه واقعاً داده رد کرد به خاطر می‌سپارد و اتصال را فقط پس از عبور یک درخواست واقعی از پروکسی داخلی «متصل» اعلام می‌کند.',
        EmbeddedCoreKind.psiphon =>
          'سایفون توربو: شبکهٔ رایگان Psiphon با هستهٔ رسمی psiphon-tunnel-core از طریق Aether 2.5.0؛ بدون حساب و بدون کانفیگ. سه روش را به‌ترتیب امتحان می‌کند — دامنه‌پوشی CDN، اتصال مستقیم به سرورهای Psiphon، و همهٔ پروتکل‌ها — روشی را که واقعاً جواب داد به خاطر می‌سپارد و اتصال را فقط پس از عبور داده از پروکسی داخلی «متصل» اعلام می‌کند.',
        EmbeddedCoreKind.tor =>
          'شبکهٔ Tor با هستهٔ Arti و پل‌های obfs4/snowflake؛ رایگان و بدون حساب. اول مسیر مستقیم و سپس پل‌ها را امتحان می‌کند و اتصال را فقط پس از عبور داده از پروکسی داخلی «متصل» اعلام می‌کند. راه‌اندازی تور ممکن است چند دقیقه طول بکشد.',
        EmbeddedCoreKind.geph =>
          'شبکهٔ رایگان Geph 5 با هستهٔ رسمی و بدون تغییر libgeph.so (نسخهٔ 5.9.5)؛ بدون ایمیل یا شماره تلفن. بار اول یک کد حساب رایگان با حل پازل اثبات‌کار روی همین گوشی ساخته و به‌صورت خصوصی ذخیره می‌شود؛ چند دقیقه ممکن است طول بکشد. اتصال فقط پس از عبور داده از پروکسی داخلی «متصل» اعلام می‌شود. فقط arm64-v8a و armeabi-v7a.',
        EmbeddedCoreKind.urnetwork =>
          'شبکهٔ رایگان URnetwork با SDK رسمی خودش (MPL-2.0)؛ بدون ایمیل و رمز عبور. بار اول پس از پذیرش قوانین URnetwork یک حساب فوری ساخته می‌شود و عبارت بازیابی برایت نمایش داده می‌شود؛ آن را جای امن نگه دار. اتصال فقط پس از عبور داده از پروکسی داخلی «متصل» اعلام می‌شود. فقط arm64-v8a.',
        EmbeddedCoreKind.lantern =>
          'شبکهٔ رایگان Lantern با هستهٔ متن‌باز Radiance (GPL-3.0)؛ بدون ثبت‌نام و بدون کانفیگ. حساب رایگان فوری را خود هسته می‌سازد و سرورها را خودش انتخاب می‌کند. فقط arm64-v8a.',
      };

  String get waitingMessage => switch (this) {
        EmbeddedCoreKind.warp =>
          'در حال جست‌وجوی گیتوی WARP و بررسی عبور داده…',
        EmbeddedCoreKind.psiphon =>
          'در حال اتصال به Psiphon Turbo (CDN، مستقیم، همهٔ پروتکل‌ها)…',
        EmbeddedCoreKind.tor => 'در حال راه‌اندازی Tor و دریافت پل…',
        EmbeddedCoreKind.geph =>
          'در حال اتصال به شبکهٔ Geph (ساخت حساب رایگان در بار اول ممکن است چند دقیقه طول بکشد)…',
        EmbeddedCoreKind.urnetwork =>
          'در حال اتصال به شبکهٔ URnetwork و پیدا کردن ارائه‌دهنده‌ها…',
        EmbeddedCoreKind.lantern =>
          'در حال اتصال به شبکهٔ Lantern و بررسی مسیر داده…',
      };
}

/// Service-level phase. [EmbeddedPhase.error] keeps the failed kind and logs
/// so the card that started it can show what went wrong.
enum EmbeddedPhase { idle, starting, connected, stopping, error }

/// Result of starting an embedded core for the Internet Radar's proxy-only
/// test (the native core with its loopback SOCKS5 port, no sing-box TUN and no
/// VPN service involved).
class CoreTestOutcome {
  const CoreTestOutcome.ready(int this.port)
      : ok = true,
        code = null,
        message = null;
  const CoreTestOutcome.failed(String this.code, String this.message)
      : ok = false,
        port = null;

  final bool ok;
  final int? port;
  final String? code;
  final String? message;
}

/// Runs the embedded cores through the Kotlin bridge, waits for their loopback
/// SOCKS5 port to answer, then connects sing-box to it so the whole device is
/// tunnelled through that core.
///
/// The app's own package is excluded from the TUN for these connections so the
/// core's outbound sockets (and its helper processes) do not loop back into
/// sing-box.
class EmbeddedCoresService extends ChangeNotifier {
  EmbeddedCoresService({
    required this.openvpn,
    required this.freeConfigs,
    required this.onServersChanged,
  });

  static const String ownPackage = 'com.takwan.takvpn';
  static const String _outboundTag = 'svvpn-embedded';

  final OpenVpnController openvpn;
  final FreeConfigsService freeConfigs;
  final VoidCallback onServersChanged;
  final SingBox _singBox = SingBox.instance;

  EmbeddedPhase _phase = EmbeddedPhase.idle;
  EmbeddedCoreKind? _kind;
  int? _port;
  int? _progress;
  List<String> _logs = const [];
  String? _error;
  final Map<EmbeddedCoreKind, bool> _available = {
    for (final kind in EmbeddedCoreKind.values) kind: false,
  };
  bool _loaded = false;
  bool _cpuSupported = true;
  String _abi = '';
  int _opSeq = 0;
  StreamSubscription<SingBoxConnectionState>? _stateSub;
  Future<void>? _stopping;
  Future<void>? _disconnecting;
  Timer? _healthTimer;
  bool _healthBusy = false;
  bool _disposed = false;

  bool get loaded => _loaded;
  bool get cpuSupported => _cpuSupported;
  String get abi => _abi;
  EmbeddedPhase get phase => _phase;
  EmbeddedCoreKind? get kind => _kind;
  EmbeddedCoreKind? get connectedKind =>
      _phase == EmbeddedPhase.connected ? _kind : null;
  int? get port => _port;
  int? get progress => _progress;
  String? get error => _error;
  List<String> get logs => _logs;
  String? get lastLogLine => _logs.isEmpty ? null : _logs.last;

  bool get isConnecting => _phase == EmbeddedPhase.starting;
  bool get isConnected => _phase == EmbeddedPhase.connected;
  bool get isStopping => _phase == EmbeddedPhase.stopping;
  bool get isActive =>
      _phase == EmbeddedPhase.starting ||
      _phase == EmbeddedPhase.connected ||
      _phase == EmbeddedPhase.stopping;

  bool isAvailable(EmbeddedCoreKind kind) => _available[kind] ?? false;

  /// The user-facing reason a core is unavailable on this device/build.
  String unavailableMessageFor(EmbeddedCoreKind kind) =>
      _unavailableMessage(kind);
  bool isKindConnected(EmbeddedCoreKind kind) =>
      _phase == EmbeddedPhase.connected && _kind == kind;
  bool isKindStarting(EmbeddedCoreKind kind) =>
      _phase == EmbeddedPhase.starting && _kind == kind;
  bool isKindStopping(EmbeddedCoreKind kind) =>
      _phase == EmbeddedPhase.stopping && _kind == kind;
  bool isKindError(EmbeddedCoreKind kind) =>
      _phase == EmbeddedPhase.error && _kind == kind;

  /// Starts an embedded core for the Internet Radar's proxy-only test: only
  /// the native core runs (with its loopback SOCKS5 port), without sing-box,
  /// without touching this service's phase or the VPN. The caller must always
  /// call [stopCoreForTest] when done. The radar tests one embedded core at a
  /// time because the native side holds a single session.
  Future<CoreTestOutcome> startCoreForTest(
    EmbeddedCoreKind kind, {
    bool Function()? cancelled,
  }) async {
    if (!_loaded) {
      try {
        final st = await NativeBridge.embeddedStatus();
        if (st != null) _applyNativeStatus(st);
        _loaded = true;
      } catch (_) {}
    }
    if (!isAvailable(kind)) {
      return CoreTestOutcome.failed('unavailable', _unavailableMessage(kind));
    }
    if (isActive) {
      return const CoreTestOutcome.failed(
        'busy',
        'اتصال فعلی برنامه هنوز بسته نشده است؛ چند لحظهٔ دیگر دوباره تلاش کن.',
      );
    }
    try {
      await NativeBridge.embeddedStop();
    } catch (_) {}
    if (cancelled?.call() ?? false) {
      return const CoreTestOutcome.failed('cancelled', 'اتصال لغو شد.');
    }
    final started = await NativeBridge.embeddedStart(
      kind.id,
      options: _startOptions(kind),
    );
    if (started == null || started['ok'] != true) {
      final code = (started?['error'] as String?) ?? 'start_failed';
      try {
        await NativeBridge.embeddedStop();
      } catch (_) {}
      return CoreTestOutcome.failed(code, _friendlyNativeError(code));
    }
    // Native side budgets (plus headroom): WARP walks 4 carriers (75s connect +
    // 25s data check each), Psiphon Turbo 3 rungs, Tor up to 9 min, Geph may
    // spend up to 9 min on its first proof-of-work registration, URnetwork and
    // Lantern allow generous connect windows.
    final timeout = switch (kind) {
      EmbeddedCoreKind.warp => const Duration(seconds: 440),
      EmbeddedCoreKind.psiphon => const Duration(seconds: 400),
      EmbeddedCoreKind.tor => const Duration(seconds: 600),
      EmbeddedCoreKind.geph => const Duration(minutes: 15),
      EmbeddedCoreKind.urnetwork => const Duration(minutes: 17),
      EmbeddedCoreKind.lantern => const Duration(minutes: 12),
    };
    final deadline = DateTime.now().add(timeout);
    while (true) {
      if (cancelled?.call() ?? false) {
        await stopCoreForTest();
        return const CoreTestOutcome.failed('cancelled', 'اتصال لغو شد.');
      }
      if (DateTime.now().isAfter(deadline)) {
        await stopCoreForTest();
        return CoreTestOutcome.failed('timeout', _friendlyNativeError('timeout'));
      }
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (cancelled?.call() ?? false) {
        await stopCoreForTest();
        return const CoreTestOutcome.failed('cancelled', 'اتصال لغو شد.');
      }
      Map<String, dynamic>? st;
      try {
        st = await NativeBridge.embeddedStatus();
      } catch (_) {
        st = null;
      }
      if (st == null) continue;
      final nativePhase = st['phase'] as String? ?? 'idle';
      final nativeKind = embeddedKindFromId(st['kind'] as String?);
      if (nativeKind != null && nativeKind != kind) continue;
      if (nativePhase == 'ready') {
        final p = (st['port'] as num?)?.toInt();
        if (p != null && p > 0) return CoreTestOutcome.ready(p);
      } else if (nativePhase == 'error') {
        final code = (st['error'] as String?) ?? 'core_exited';
        await stopCoreForTest();
        return CoreTestOutcome.failed(code, _friendlyNativeError(code));
      } else if (nativePhase == 'idle') {
        await stopCoreForTest();
        return CoreTestOutcome.failed('stopped', _friendlyNativeError('stopped'));
      }
    }
  }

  /// Stops a core started with [startCoreForTest] without touching sing-box or
  /// this service's own state.
  Future<void> stopCoreForTest() async {
    try {
      await NativeBridge.embeddedStop();
    } catch (_) {}
  }

  /// Short Persian status line while the current core is connecting.
  String? get progressText {
    if (_phase != EmbeddedPhase.starting || _kind == null) return null;
    final p = _progress;
    return p == null
        ? _kind!.waitingMessage
        : '${_kind!.waitingMessage} ($p٪)';
  }

  /// Loads availability from the native side and adopts a still-running
  /// embedded session if the app UI/engine was recreated while connected.
  Future<void> init() async {
    try {
      final st = await NativeBridge.embeddedStatus();
      if (st != null) {
        _applyNativeStatus(st);
        final nativePhase = st['phase'] as String? ?? 'idle';
        final kind = embeddedKindFromId(st['kind'] as String?);
        if (nativePhase == 'ready' && kind != null) {
          var ours = false;
          if (_singBox.status.isActive) {
            try {
              final last = await _singBox.getLastConfig();
              ours = last != null && last.contains(_outboundTag);
            } catch (_) {}
          }
          if (ours) {
            _kind = kind;
            _phase = EmbeddedPhase.connected;
            _port = (st['port'] as num?)?.toInt();
            _logs = _parseLogs(st['logs']);
            _singBox.reloadOnRulesChange = false;
            _startHealthWatch();
          } else {
            await NativeBridge.embeddedStop();
            _reset();
          }
        } else if (nativePhase != 'idle') {
          // A previous engine left the native core half-started or failed.
          await NativeBridge.embeddedStop();
          _reset();
        } else {
          // No tracked session in this engine; remove any orphaned helper left
          // behind if the Android process was killed during an earlier session.
          try {
            await NativeBridge.embeddedStop();
          } catch (_) {}
        }
      }
    } catch (_) {}
    _stateSub = _singBox.watchConnectionState().listen(_onSingBoxState);
    _loaded = true;
    _notify();
  }

  void _onSingBoxState(SingBoxConnectionState state) {
    if (_phase == EmbeddedPhase.connected &&
        state.status == SingBoxConnectionStatus.disconnected) {
      // The VPN was stopped outside the embedded controls (notification stop,
      // system revoke, ...); release the child process as well.
      unawaited(stopIfNeeded());
    }
  }

  /// Options forwarded to the native core launcher. WARP defaults to MASQUE
  /// with the TURBO scan (fastest real endpoint search, same as MLM VPN's
  /// default); Tor asks BridgeDB for Iran's bridges first.
  Map<String, dynamic> _startOptions(EmbeddedCoreKind kind) => switch (kind) {
        EmbeddedCoreKind.warp => const {
            'protocol': 'masque',
            'scan': 'turbo',
            'ip': 'v4',
          },
        EmbeddedCoreKind.tor => const {'torCountry': 'ir'},
        _ => const <String, dynamic>{},
      };

  Future<void> toggle(EmbeddedCoreKind kind) async {
    if (isKindConnected(kind) || isKindStarting(kind)) {
      await disconnect();
    } else if (_phase == EmbeddedPhase.error && _kind == kind) {
      await connect(kind);
    } else if (_phase != EmbeddedPhase.stopping &&
        _phase != EmbeddedPhase.starting) {
      await connect(kind);
    }
  }

  Future<void> connect(EmbeddedCoreKind kind) async {
    if (_phase == EmbeddedPhase.starting || _phase == EmbeddedPhase.stopping) {
      return;
    }
    if (!_loaded) {
      // Make sure availability is known before refusing a core.
      try {
        final st = await NativeBridge.embeddedStatus();
        if (st != null) _applyNativeStatus(st);
        _loaded = true;
      } catch (_) {}
    }
    if (!isAvailable(kind)) {
      _kind = kind;
      _phase = EmbeddedPhase.error;
      _port = null;
      _progress = null;
      _error = _unavailableMessage(kind);
      _logs = const [];
      _notify();
      onServersChanged();
      return;
    }

    final seq = ++_opSeq;
    _stopping = null;
    _kind = kind;
    _phase = EmbeddedPhase.starting;
    _port = null;
    _progress = null;
    _error = null;
    _logs = const [];
    _notify();
    onServersChanged();

    try {
      // Only one VPN can be active on Android: stop OpenVPN and any sing-box
      // tunnel before starting a new core.
      if (openvpn.isActive) {
        try {
          await openvpn.disconnect();
        } catch (_) {}
      }
      if (_singBox.status.isActive) {
        try {
          await _singBox.disconnect();
        } catch (_) {}
      }
      if (seq != _opSeq) return;
      freeConfigs.cancelForConnection();
      await NativeBridge.embeddedStop();
      if (seq != _opSeq) return;

      final started = await NativeBridge.embeddedStart(
        kind.id,
        options: _startOptions(kind),
      );
      if (seq != _opSeq) return;
      if (started == null || started['ok'] != true) {
        _applyNativeStatus(started ?? const {});
        _phase = EmbeddedPhase.error;
        _progress = null;
        _error = _friendlyNativeError(
          (started?['error'] as String?) ?? 'start_failed',
        );
        _logs = _parseLogs(started?['logs']);
        _notify();
        onServersChanged();
        return;
      }
      _applyNativeStatus(started);
      _logs = _parseLogs(started['logs']);
      _notify();

      final readyPort = await _waitReady(kind, seq);
      if (readyPort == null || seq != _opSeq) return;
      _port = readyPort;

      try {
        await _singBox.requestNotificationPermission();
      } catch (_) {}
      if (seq != _opSeq) return;

      final stored = await _singBox.getRoutingRules();
      if (seq != _opSeq) return;
      final outbound = jsonEncode({
        'type': 'socks',
        'tag': _outboundTag,
        'server': '127.0.0.1',
        'server_port': readyPort,
        'version': '5',
      });
      // Keep the temporary own-package bypass intact: the stored rules do not
      // contain it, so prevent sing-box from re-applying them while this core
      // owns the tunnel.
      _singBox.reloadOnRulesChange = false;
      try {
        await _singBox.connect(outbound, rules: _rulesWithOwnBypass(stored));
      } on SingBoxPermissionException {
        if (seq != _opSeq) return;
        await _fail('permission_denied', seq);
        return;
      } on SingBoxCancelledException {
        if (seq == _opSeq) {
          await _fail('cancelled', seq);
        }
        return;
      } on SingBoxException catch (e) {
        if (seq != _opSeq) return;
        await _fail(e.message, seq, raw: true);
        return;
      } catch (e) {
        if (seq != _opSeq) return;
        await _fail(e.toString(), seq, raw: true);
        return;
      }
      if (seq != _opSeq) {
        // Another mode took over while sing-box was starting; never leave a
        // stale tunnel pointing at an embedded core that has been stopped.
        await _disconnectIfOurs();
        return;
      }
      _phase = EmbeddedPhase.connected;
      _progress = null;
      _error = null;
      _startHealthWatch();
      _notify();
      onServersChanged();
    } catch (e) {
      if (seq != _opSeq) return;
      await _fail(e.toString(), seq, raw: true);
    }
  }

  Future<int?> _waitReady(EmbeddedCoreKind kind, int seq) async {
    final timeout = switch (kind) {
      EmbeddedCoreKind.warp => const Duration(seconds: 440),
      EmbeddedCoreKind.psiphon => const Duration(seconds: 400),
      EmbeddedCoreKind.tor => const Duration(seconds: 600),
      EmbeddedCoreKind.geph => const Duration(minutes: 15),
      EmbeddedCoreKind.urnetwork => const Duration(minutes: 17),
      EmbeddedCoreKind.lantern => const Duration(minutes: 12),
    };
    final deadline = DateTime.now().add(timeout);
    while (seq == _opSeq && _phase == EmbeddedPhase.starting) {
      if (DateTime.now().isAfter(deadline)) {
        await _fail('timeout', seq);
        return null;
      }
      await Future<void>.delayed(const Duration(milliseconds: 450));
      if (seq != _opSeq || _phase != EmbeddedPhase.starting) return null;
      final st = await NativeBridge.embeddedStatus();
      if (seq != _opSeq || st == null) continue;
      _applyNativeStatus(st);
      _logs = _parseLogs(st['logs']);
      final nativePhase = st['phase'] as String? ?? 'idle';
      final nativeKind = embeddedKindFromId(st['kind'] as String?);
      if (nativeKind != null && nativeKind != kind) continue;
      if (nativePhase == 'ready') {
        final p = (st['port'] as num?)?.toInt();
        if (p != null && p > 0) {
          _port = p;
          _progress = null;
          _notify();
          return p;
        }
      } else if (nativePhase == 'error') {
        final code = (st['error'] as String?) ?? 'core_exited';
        _error = _friendlyNativeError(code);
        _phase = EmbeddedPhase.error;
        _progress = null;
        await NativeBridge.embeddedStop();
        if (seq == _opSeq) {
          _notify();
          onServersChanged();
        }
        return null;
      } else if (nativePhase == 'idle') {
        await _fail('stopped', seq);
        return null;
      }
      _notify();
    }
    return null;
  }

  Future<void> _fail(String message, int seq, {bool raw = false}) async {
    if (seq != _opSeq) return;
    _stopHealthWatch();
    _singBox.reloadOnRulesChange = true;
    _error = raw ? _friendlyRaw(message) : _friendlyNativeError(message);
    _phase = EmbeddedPhase.error;
    _progress = null;
    _notify();
    onServersChanged();
    try {
      if (_singBox.status.isActive) {
        await _singBox.disconnect();
      }
    } catch (_) {}
    try {
      await NativeBridge.embeddedStop();
    } catch (_) {}
    if (seq == _opSeq) _notify();
  }

  Future<void> _disconnectIfOurs() async {
    try {
      if (!_singBox.status.isActive) return;
      final last = await _singBox.getLastConfig();
      if (last != null && last.contains(_outboundTag)) {
        await _singBox.disconnect();
      }
    } catch (_) {}
  }

  void _startHealthWatch() {
    _healthTimer?.cancel();
    _healthTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      unawaited(_pollHealth());
    });
  }

  void _stopHealthWatch() {
    _healthTimer?.cancel();
    _healthTimer = null;
    _healthBusy = false;
  }

  /// Detects a child core that exited after the connection was established
  /// (crash, OOM kill, ...) and tears down the now-dead sing-box tunnel.
  Future<void> _pollHealth() async {
    if (_healthBusy || _phase != EmbeddedPhase.connected) return;
    final seq = _opSeq;
    _healthBusy = true;
    try {
      final st = await NativeBridge.embeddedStatus();
      if (seq != _opSeq || _phase != EmbeddedPhase.connected || st == null) {
        return;
      }
      final nativePhase = st['phase'] as String? ?? 'idle';
      final nativeKind = embeddedKindFromId(st['kind'] as String?);
      final logs = _parseLogs(st['logs']);
      if (!listEquals(logs, _logs)) {
        _logs = logs;
        _notify();
      }
      if (nativePhase == 'ready' && nativeKind == _kind) return;
      _stopHealthWatch();
      if (nativePhase == 'error') {
        await _fail((st['error'] as String?) ?? 'core_exited', seq);
      } else {
        await _fail('core_exited', seq);
      }
    } catch (_) {
      // Transient bridge failure; the next tick retries.
    } finally {
      _healthBusy = false;
    }
  }

  /// Stops the embedded connection (disconnecting sing-box as well).
  Future<void> disconnect() {
    final existing = _disconnecting;
    if (existing != null) return existing;
    final future = _doDisconnect();
    _disconnecting = future;
    future.whenComplete(() {
      if (identical(_disconnecting, future)) _disconnecting = null;
    });
    return future;
  }

  Future<void> _doDisconnect() async {
    ++_opSeq;
    final hadEmbedded = _kind != null || _phase != EmbeddedPhase.idle;
    if (hadEmbedded) {
      _phase = EmbeddedPhase.stopping;
      _error = null;
      _notify();
      onServersChanged();
    }
    try {
      await _singBox.disconnect();
    } catch (_) {}
    try {
      await NativeBridge.embeddedStop();
    } catch (_) {}
    _reset();
    _notify();
    onServersChanged();
  }

  /// Stops a running/starting embedded core without touching sing-box. Used
  /// by the sing-box state listener after an external VPN stop.
  Future<void> stopIfNeeded() {
    if (_phase == EmbeddedPhase.idle && _kind == null) {
      return Future<void>.value();
    }
    final existing = _stopping;
    if (existing != null) return existing;
    final future = _doStopIfNeeded();
    _stopping = future;
    future.whenComplete(() {
      if (identical(_stopping, future)) _stopping = null;
    });
    return future;
  }

  Future<void> _doStopIfNeeded() async {
    ++_opSeq;
    final had = _kind != null || _phase != EmbeddedPhase.idle;
    if (had) {
      _phase = EmbeddedPhase.stopping;
      _notify();
    }
    try {
      await NativeBridge.embeddedStop();
    } catch (_) {}
    _reset();
    _notify();
    if (had) onServersChanged();
  }

  /// Stops any embedded core before another engine (sing-box server, OpenVPN)
  /// is started. Disconnects sing-box first when the embedded core owned it.
  Future<void> stopForOtherMode() async {
    ++_opSeq;
    final ownedSingBox = _phase == EmbeddedPhase.connected ||
        _phase == EmbeddedPhase.starting;
    final had = _kind != null || _phase != EmbeddedPhase.idle;
    if (had) {
      _phase = EmbeddedPhase.stopping;
      _notify();
    }
    if (ownedSingBox) {
      try {
        await _singBox.disconnect();
      } catch (_) {}
    }
    try {
      await NativeBridge.embeddedStop();
    } catch (_) {}
    _reset();
    if (had) {
      _notify();
      onServersChanged();
    }
  }

  /// Dismisses an error card without starting anything new.
  Future<void> dismissError() async {
    if (_phase != EmbeddedPhase.error) return;
    ++_opSeq;
    try {
      await NativeBridge.embeddedStop();
    } catch (_) {}
    _reset();
    _notify();
    onServersChanged();
  }

  /// Re-reads the native log tail (e.g. when opening the Services/Logs tabs).
  /// Keeps the last logs of a failed attempt so the error dialog stays useful.
  Future<void> refreshLogs() async {
    try {
      final st = await NativeBridge.embeddedStatus();
      if (st != null) {
        _applyNativeStatus(st);
        final nativeLogs = _parseLogs(st['logs']);
        if (nativeLogs.isNotEmpty || _phase != EmbeddedPhase.error) {
          _logs = nativeLogs;
        }
        _notify();
      }
    } catch (_) {}
  }

  /// Makes sure the app's own UID is excluded from sing-box's TUN so the
  /// embedded core's loopback connection and its child processes never loop
  /// back through the VPN.
  SingBoxRoutingRules _rulesWithOwnBypass(SingBoxRoutingRules stored) {
    if (stored.proxyApps.isNotEmpty) {
      final filtered =
          stored.proxyApps.where((p) => p != ownPackage).toList();
      if (filtered.isNotEmpty) {
        return stored.copyWith(proxyApps: filtered);
      }
    }
    final bypass = [
      ...stored.bypassApps.where((p) => p != ownPackage),
      ownPackage,
    ];
    return stored.copyWith(proxyApps: const [], bypassApps: bypass);
  }

  void _applyNativeStatus(Map<String, dynamic> st) {
    final avail = st['available'];
    if (avail is Map) {
      for (final kind in EmbeddedCoreKind.values) {
        _available[kind] = avail[kind.id] == true;
      }
    }
    if (st['abi'] is String) _abi = st['abi'] as String;
    if (st['cpuSupported'] is bool) {
      _cpuSupported = st['cpuSupported'] as bool;
    }
    if (st['progress'] is num) {
      _progress = (st['progress'] as num).toInt();
    } else if (st['progress'] == null && _phase != EmbeddedPhase.starting) {
      _progress = null;
    }
  }

  List<String> _parseLogs(Object? raw) {
    if (raw is! List) return const [];
    return raw
        .whereType<String>()
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
  }

  String _unavailableMessage(EmbeddedCoreKind kind) {
    if (!_cpuSupported) {
      return 'پردازندهٔ این دستگاه از هستهٔ داخلی پشتیبانی نمی‌کند (فقط arm64-v8a، armeabi-v7a و x86_64).';
    }
    if (kind == EmbeddedCoreKind.geph) {
      return 'هستهٔ Geph فقط روی پردازنده‌های arm64-v8a و armeabi-v7a در دسترس است و برای پردازندهٔ این دستگاه (${_abi.isEmpty ? 'نامشخص' : _abi}) در برنامه قرار ندارد.';
    }
    if (kind == EmbeddedCoreKind.urnetwork ||
        kind == EmbeddedCoreKind.lantern) {
      return 'هستهٔ ${kind.shortName} فقط روی پردازنده‌های arm64-v8a در دسترس است و برای پردازندهٔ این دستگاه (${_abi.isEmpty ? 'نامشخص' : _abi}) در برنامه قرار ندارد.';
    }
    return 'هستهٔ ${kind.shortName} در این نسخه از برنامه پیدا نشد. برنامه را دوباره نصب کن.';
  }

  String _friendlyNativeError(String code) {
    final c = code.trim();
    if (c == 'cpu_unsupported') {
      return 'پردازندهٔ این دستگاه از هستهٔ داخلی پشتیبانی نمی‌کند (فقط arm64-v8a، armeabi-v7a و x86_64).';
    }
    if (c == 'missing_core' ||
        c == 'missing_psiphon' ||
        c == 'missing_lyrebird') {
      return 'هستهٔ داخلی در این نسخه از برنامه پیدا نشد. برنامه را دوباره نصب کن.';
    }
    if (c == 'missing_geph') {
      return 'هستهٔ Geph در این نسخه برای پردازندهٔ این دستگاه موجود نیست (Geph فقط arm64-v8a و armeabi-v7a را پشتیبانی می‌کند).';
    }
    if (c == 'missing_urnetwork') {
      return 'هستهٔ URnetwork در این نسخه برای پردازندهٔ این دستگاه موجود نیست (URnetwork فقط arm64-v8a را پشتیبانی می‌کند).';
    }
    if (c == 'missing_lantern') {
      return 'هستهٔ Lantern در این نسخه برای پردازندهٔ این دستگاه موجود نیست (Lantern فقط arm64-v8a را پشتیبانی می‌کند).';
    }
    if (c == 'warp_failed' || c.startsWith('warp_failed:') ||
        c == 'warp_probe_failed') {
      return 'اتصال WARP برقرار نشد: هیچ‌کدام از حامل‌های HTTP/3، HTTP/2، HTTP/2+تکه‌تکه و HTTP/2 نیمه‌پایتون روی این شبکه تونل را بالا نیاوردند یا داده از آن عبور نکرد. فیلترینگ یا ضعف شبکه را بررسی کن و دوباره تلاش کن.';
    }
    if (c == 'psiphon_failed' || c.startsWith('psiphon_failed:') ||
        c == 'psiphon_probe_failed') {
      return 'اتصال Psiphon Turbo برقرار نشد: هیچ‌کدام از روش‌های CDN، مستقیم و همهٔ پروتکل‌ها تونل را بالا نیاوردند یا داده از آن عبور نکرد. شبکه یا فیلترینگ را بررسی کن و دوباره تلاش کن.';
    }
    if (c == 'tor_failed' || c.startsWith('tor_failed:')) {
      return 'اتصال Tor برقرار نشد: تور از مسیر مستقیم یا پل‌ها در زمان مقرر نتوانست تونل را راه بیندازد. شبکه یا فیلترینگ را بررسی کن و دوباره تلاش کن.';
    }
    if (c == 'tor_probe_failed') {
      return 'تونل Tor بالا آمد ولی داده از پروکسی داخلی آن عبور نکرد؛ اتصال «متصل» اعلام نشد. دوباره تلاش کن.';
    }
    if (c == 'geph_data_probe_failed') {
      return 'تونل Geph بالا آمد ولی داده از پروکسی داخلی آن عبور نکرد؛ اتصال «متصل» اعلام نشد. دوباره تلاش کن.';
    }
    if (c == 'urnetwork_data_probe_failed') {
      return 'تونل URnetwork بالا آمد ولی داده از پروکسی داخلی آن عبور نکرد؛ اتصال «متصل» اعلام نشد. دوباره تلاش کن.';
    }
    if (c == 'urnetwork_no_account') {
      return 'حساب URnetwork روی این گوشی ساخته نشده است. دکمهٔ اتصال URnetwork را بزن تا پس از پذیرش قوانین، حساب فوری ساخته شود یا با عبارت بازیابی وارد شوی.';
    }
    if (c == 'urnetwork_logged_out') {
      return 'URnetwork ورود این حساب را نپذیرفت. با گزینهٔ «بازیابی حساب URnetwork» و عبارت بازیابی دوباره وارد شو.';
    }
    if (c.startsWith('urnetwork_refused')) {
      if (c.contains('client_limit')) {
        return 'حساب URnetwork به سقف تعداد دستگاه‌هایش رسیده است. چند دقیقهٔ دیگر دوباره تلاش کن.';
      }
      if (c.contains('upgrade_required')) {
        return 'طرح رایگان این حساب URnetwork اجازهٔ دستگاه دیگری نمی‌دهد.';
      }
      return 'سرور URnetwork اتصال این دستگاه را نپذیرفت. دوباره تلاش کن.';
    }
    if (c == 'urnetwork_timeout') {
      return 'زمان اتصال به URnetwork تمام شد. ممکن است شبکه یا فیلترینگ مانع دسترسی به سرورهای URnetwork شود؛ دوباره تلاش کن.';
    }
    if (c.startsWith('urnetwork_failed:')) {
      final raw = c.substring('urnetwork_failed:'.length).trim();
      if (raw.startsWith('core_exited')) {
        return 'هستهٔ URnetwork پیش از برقراری اتصال متوقف شد. اتصال اینترنت را بررسی کن و دوباره تلاش کن.';
      }
      return 'موتور URnetwork خطا داد: ${raw.isEmpty ? 'خطای نامشخص' : raw}';
    }
    if (c == 'lantern_exhausted') {
      return 'همهٔ سرورهای Lantern شکست خوردند. اتصال اینترنت را بررسی کن و دوباره تلاش کن.';
    }
    if (c == 'lantern_timeout') {
      return 'زمان اتصال به Lantern تمام شد. ممکن است شبکه یا فیلترینگ مانع شود؛ دوباره تلاش کن.';
    }
    if (c.startsWith('lantern_failed:')) {
      final raw = c.substring('lantern_failed:'.length).trim();
      if (raw.startsWith('core_exited')) {
        return 'هستهٔ Lantern پیش از برقراری اتصال متوقف شد. اتصال اینترنت را بررسی کن و دوباره تلاش کن.';
      }
      return 'موتور Lantern خطا داد: ${raw.isEmpty ? 'خطای نامشخص' : raw}';
    }
    if (c == 'geph_query_start_failed') {
      return 'راه‌اندازی موتور Geph برای ساخت حساب رایگان ممکن نشد. اتصال اینترنت را بررسی کن و دوباره تلاش کن.';
    }
    if (c == 'geph_registration_failed' || c == 'geph_bad_account_code') {
      return 'ساخت حساب رایگان Geph کامل نشد (پازل اثبات‌کار یا ارتباط با سرورهای Geph). دوباره تلاش کن.';
    }
    if (c == 'geph_connect_timeout' || c == 'geph_socks_not_ready') {
      return 'زمان اتصال به شبکهٔ Geph تمام شد. ممکن است شبکه یا فیلترینگ مانع شده باشد؛ دوباره تلاش کن.';
    }
    if (c == 'geph_exited_early') {
      return 'موتور Geph پیش از برقراری اتصال متوقف شد. اتصال اینترنت را بررسی کن و دوباره تلاش کن.';
    }
    if (c.startsWith('geph_failed:')) {
      final raw = c.substring('geph_failed:'.length).trim();
      return 'موتور Geph خطا داد: ${raw.isEmpty ? 'خطای نامشخص' : raw}';
    }
    if (c == 'timeout') {
      return 'زمان اتصال تمام شد. شبکه یا فیلترینگ را بررسی کن و دوباره تلاش کن.';
    }
    if (c == 'permission_denied') {
      return 'اجازهٔ VPN داده نشد. برای اتصال باید پنجرهٔ اجازهٔ اندروید را تأیید کنی.';
    }
    if (c == 'stopped' || c == 'cancelled' || c == 'superseded') {
      return 'اتصال لغو شد.';
    }
    if (c.startsWith('core_exited')) {
      return 'هستهٔ داخلی متوقف شد. اتصال اینترنت را بررسی کن و دوباره تلاش کن.';
    }
    if (c == 'spawn_failed') {
      return 'اجرای هستهٔ داخلی ممکن نشد (اجرای فایل اجرایی توسط سیستم مسدود شد).';
    }
    if (c == 'unknown_kind') {
      return 'سرویس داخلی انتخاب‌شده شناخته نشد.';
    }
    if (c == 'not_attached' || c == 'missing_plugin') {
      return 'پل بومی برنامه در دسترس نیست.';
    }
    if (c.startsWith('start_failed') || c.startsWith('error:')) {
      return 'شروع هستهٔ داخلی با خطا روبه‌رو شد.';
    }
    return _friendlyRaw(c.isEmpty ? 'اتصال ناموفق بود.' : c);
  }

  String _friendlyRaw(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return 'اتصال ناموفق بود.';
    return text.length > 260 ? '${text.substring(0, 260)}…' : text;
  }

  void _reset() {
    _stopHealthWatch();
    _singBox.reloadOnRulesChange = true;
    _phase = EmbeddedPhase.idle;
    _kind = null;
    _port = null;
    _progress = null;
    _error = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopHealthWatch();
    _singBox.reloadOnRulesChange = true;
    _stateSub?.cancel();
    super.dispose();
  }
}
