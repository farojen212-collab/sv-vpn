/// SV VPN's Internet Radar: one run = pause the app's own VPN (with the
/// user's consent), diagnose the line beside a QUICK pass (each method's
/// single variant, so a first healthy answer comes in seconds), sample the
/// line's own speed, then a DEEP pass (other variants; currently each method
/// has one) and a final close.
///
/// Every result is written to disk as it lands. A stop, a network change,
/// another VPN coming up or the line going away for good ends the run safely:
/// the results so far stay, labelled with the network they belong to and
/// marked partial.
///
/// Ported from MLM Scout's ScoutEngine (Original developer: mlmvpn —
/// https://github.com/mlmvpn, GPL-3.0), adapted to SV VPN's real engines:
/// embedded cores are started proxy-only (no TUN), the active sing-box server
/// runs in sing-box's proxy-only mode, and OpenVPN is tested through its own
/// TUN with the heartbeat and foreign-VPN guard suspended while our own
/// tunnel is up.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:openvpn_flutter/openvpn_flutter.dart' show VPNStage;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sing_box/sing_box.dart';

import '../embedded_cores_service.dart';
import '../free_configs_service.dart';
import '../native_bridge.dart';
import '../openvpn_controller.dart';
import 'radar_line.dart';
import 'radar_models.dart';
import 'radar_net.dart';
import 'socks_relay.dart';

/// How many finished runs are kept (newest first).
const int kRadarHistoryMax = 5;

/// How many earlier runs on the same network feed the trust bonus/ordering.
const int kRadarHistoryPerNet = 5;

const String _kRadarPrefsKey = 'takvpn_radar_runs_v1';
const int _kStabilityTries = 6;
const int _kStabilityGapMs = 1200;

typedef RadarNetworkInfo = Future<Map<String, dynamic>?> Function();

enum RadarCheckKind { ok, ourVpn, foreignVpn, scanning, offline }

/// What [RadarController.check] says about starting a run right now.
class RadarCheck {
  const RadarCheck._(this.kind, {this.label});

  final RadarCheckKind kind;

  /// Which of our own connections is up (for the pause question).
  final String? label;

  static const RadarCheck ok = RadarCheck._(RadarCheckKind.ok);
  static const RadarCheck foreignVpn = RadarCheck._(RadarCheckKind.foreignVpn);
  static const RadarCheck scanning = RadarCheck._(RadarCheckKind.scanning);
  static const RadarCheck offline = RadarCheck._(RadarCheckKind.offline);
  static RadarCheck ourVpn(String label) =>
      RadarCheck._(RadarCheckKind.ourVpn, label: label);
}

/// A run as it ends: anything still waiting or under test says why it has no
/// answer. Healthy results stay as they are.
RadarRun closeRadarRun(
  RadarRun r,
  RadarEndReason end, {
  bool interrupted = false,
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  final why = interrupted || end == RadarEndReason.interrupted
      ? 'بررسی نیمه‌کاره ماند'
      : switch (end) {
          RadarEndReason.networkChanged => 'شبکه عوض شد',
          RadarEndReason.lineDown => 'اینترنت قطع شد',
          RadarEndReason.vpnStarted => 'یک VPN روشن شد',
          RadarEndReason.interrupted => 'بررسی نیمه‌کاره ماند',
          RadarEndReason.done || RadarEndReason.stopped => 'لغو شد',
        };
  final methods = <String, RadarMethodResult>{};
  for (final e in r.methods.entries) {
    final m = e.value;
    if (m.status.finished && m.pending == 0 && m.step == null) {
      methods[e.key] = m;
      continue;
    }
    final variants = m.variants
        .map(
          (v) => v.status == RadarStatus.checking
              ? v.copyWith(
                  status: RadarStatus.inconclusive,
                  reason: 'تست کامل نشد',
                )
              : v,
        )
        .toList(growable: false);
    final RadarStatus st;
    if (variants.any((v) => v.status == RadarStatus.works)) {
      st = RadarStatus.works;
    } else if (variants.any((v) => v.status == RadarStatus.weak)) {
      st = RadarStatus.weak;
    } else if (m.status == RadarStatus.checking && interrupted) {
      st = RadarStatus.inconclusive;
    } else {
      st = RadarStatus.cancelled;
    }
    final reason = st.healthy
        ? m.reason
        : (st == RadarStatus.inconclusive ? 'تست کامل نشد' : why);
    methods[e.key] = m.copyWith(
      status: st,
      variants: variants,
      clearStep: true,
      clearStepNote: true,
      reason: reason,
      clearReason: reason == null,
    );
  }
  return RadarRun(
    id: r.id,
    netKey: r.netKey,
    netLabel: r.netLabel,
    startedAt: r.startedAt,
    finishedAt: now,
    end: end,
    line: r.line,
    methods: methods,
    pausedLabel: r.pausedLabel,
    restored: r.restored,
  );
}

/// History counts (worked, tested) per method on one network.
Map<String, ({int ok, int runs})> radarHistoryOf(
  List<RadarRun> runs,
  String netKey, {
  String? excludeRunId,
  int perNet = kRadarHistoryPerNet,
}) {
  final out = <String, ({int ok, int runs})>{};
  var seen = 0;
  for (final r in runs) {
    if (r.netKey != netKey || r.finishedAt == null || r.id == excludeRunId) {
      continue;
    }
    if (seen >= perNet) break;
    seen++;
    for (final m in r.methods.values) {
      if (!(m.status.healthy || m.status == RadarStatus.failed)) continue;
      final cur = out[m.id] ?? (ok: 0, runs: 0);
      out[m.id] = (
        ok: cur.ok + (m.status == RadarStatus.works ? 1 : 0),
        runs: cur.runs + 1,
      );
    }
  }
  return out;
}

enum _RadarPath { embedded, singbox, openvpn }

class _RadarVariantDef {
  const _RadarVariantDef({
    required this.methodId,
    required this.id,
    required this.label,
    required this.path,
    this.embeddedKind,
    this.server,
    this.profile,
  });

  final String methodId;
  final String id;
  final String label;
  final _RadarPath path;

  /// Every method here is line-agnostic (the engine picks its own family).
  RadarFam get fam => RadarFam.auto;
  final EmbeddedCoreKind? embeddedKind;
  final SingBoxServerConfig? server;
  final OvpnProfile? profile;

  /// Each method has a single variant today, so it always runs in the QUICK
  /// pass (the pass meant to surface a first healthy answer quickly).
  bool get quick => true;
}

class _Planned {
  _Planned(this.adapter, this.variants, this.index);

  final RadarMethodInfo adapter;
  final List<_RadarVariantDef> variants;
  final int index;
}

class _Readiness {
  const _Readiness.ready(this.variants)
      : status = null,
        reason = null;
  const _Readiness.notReady(this.status, this.reason) : variants = const [];

  final RadarStatus? status;
  final String? reason;
  final List<_RadarVariantDef> variants;

  bool get isReady => status == null;
}

class _PausedVpn {
  const _PausedVpn({
    this.openvpnProfile,
    this.embeddedKind,
    this.singboxServer,
    required this.label,
  });

  final OvpnProfile? openvpnProfile;
  final EmbeddedCoreKind? embeddedKind;
  final SingBoxServerConfig? singboxServer;
  final String label;
}

/// The line's own heartbeat: a small direct TCP test every few seconds. A
/// test that failed while the line was down is run again once it is back —
/// never written down as the method's failure.
class _Heartbeat {
  _Heartbeat({
    required this.abort,
    required this.onChange,
    required this.onLineDown,
    required this.suspended,
  });

  final RadarAbort abort;
  final void Function(bool down) onChange;
  final VoidCallback onLineDown;
  final bool Function() suspended;

  bool down = false;
  int downEvents = 0;
  int _downSince = 0;
  bool _stop = false;

  void stop() {
    _stop = true;
  }

  Future<void> run() async {
    var misses = 0;
    InternetAddress? aparat;
    try {
      final list = await InternetAddress.lookup('www.aparat.com')
          .timeout(const Duration(seconds: 2));
      for (final a in list) {
        if (a.type == InternetAddressType.IPv4) {
          aparat = a;
          break;
        }
      }
      aparat ??= list.isEmpty ? null : list.first;
    } catch (_) {
      aparat = null;
    }
    final targets = <(InternetAddress?, String?, int)>[
      (aparat, null, 443),
      (InternetAddress.tryParse('8.8.8.8'), null, 443),
      (InternetAddress.tryParse('1.1.1.1'), null, 443),
    ];
    while (!_stop && !abort.aborted) {
      if (suspended()) {
        misses = 0;
        try {
          await radarSleep(400, abort);
        } on RadarAborted {
          return;
        }
        continue;
      }
      var ok = false;
      for (final t in targets) {
        if (_stop || abort.aborted) return;
        if (suspended()) break;
        if (t.$1 == null && t.$2 == null) continue;
        try {
          final ms = await radarTcpTime(
            address: t.$1,
            host: t.$2,
            port: t.$3,
            timeoutMs: 1500,
            abort: abort,
          );
          if (ms != null) {
            ok = true;
            break;
          }
        } on RadarAborted {
          return;
        } catch (_) {
          // Try the next target.
        }
      }
      if (_stop || abort.aborted) return;
      if (suspended()) {
        misses = 0;
        try {
          await radarSleep(400, abort);
        } on RadarAborted {
          return;
        }
        continue;
      }
      if (ok) {
        misses = 0;
        if (down) {
          down = false;
          onChange(false);
        }
      } else if (!down && ++misses >= 2) {
        down = true;
        downEvents++;
        _downSince = DateTime.now().millisecondsSinceEpoch;
        onChange(true);
      }
      if (down &&
          DateTime.now().millisecondsSinceEpoch - _downSince > 90000) {
        onLineDown();
        return;
      }
      try {
        await radarSleep(down ? 2000 : 4000, abort);
      } on RadarAborted {
        return;
      }
    }
  }

  Future<bool> awaitUp(int withinMs, RadarAbort abort) async {
    final deadline = DateTime.now().add(Duration(milliseconds: withinMs));
    while (down) {
      if (abort.aborted) return false;
      if (DateTime.now().isAfter(deadline)) return false;
      try {
        await radarSleep(300, abort);
      } on RadarAborted {
        return false;
      }
    }
    return true;
  }
}

/// Watches the network for the run: another network, or a VPN coming up ends
/// the run safely — results so far stay with the network they were measured
/// on. No network at all is the heartbeat's business.
class _NetGuard {
  _NetGuard({
    required this.netKey,
    required this.networkInfo,
    required this.abort,
    required this.suspended,
    required this.onVpnStarted,
    required this.onNetworkChanged,
  });

  final String netKey;
  final RadarNetworkInfo networkInfo;
  final RadarAbort abort;
  final bool Function() suspended;
  final VoidCallback onVpnStarted;
  final VoidCallback onNetworkChanged;
  bool _stop = false;

  void stop() {
    _stop = true;
  }

  Future<void> run() async {
    var changedStreak = 0;
    while (!_stop && !abort.aborted) {
      try {
        await radarSleep(2500, abort);
      } on RadarAborted {
        return;
      }
      if (_stop || abort.aborted) return;
      if (suspended()) {
        changedStreak = 0;
        continue;
      }
      final snap = await radarLineSnapshot(networkInfo: networkInfo);
      if (_stop || abort.aborted) return;
      if (suspended()) {
        changedStreak = 0;
        continue;
      }
      if (snap.vpnActive) {
        onVpnStarted();
        return;
      }
      if (!snap.online) {
        changedStreak = 0;
        continue;
      }
      if (snap.netKey != netKey) {
        changedStreak++;
        if (changedStreak >= 2) {
          onNetworkChanged();
          return;
        }
      } else {
        changedStreak = 0;
      }
    }
  }
}

/// Stops a run once its abort fires; shared with the probe layer.
Future<void> radarSleep(int ms, RadarAbort abort) async {
  if (abort.aborted) throw const RadarAborted();
  await Future.any<void>([
    Future<void>.delayed(Duration(milliseconds: ms)),
    abort.whenAborted,
  ]);
  if (abort.aborted) throw const RadarAborted();
}

bool _isFullSingBoxConfig(String config) {
  try {
    final decoded = jsonDecode(config);
    if (decoded is Map) {
      return decoded.containsKey('outbounds') ||
          decoded.containsKey('inbounds') ||
          decoded.containsKey('route') ||
          decoded.containsKey('endpoints');
    }
  } catch (_) {}
  return false;
}

String _short(String s) {
  final t = s.trim();
  return t.length > 200 ? '${t.substring(0, 200)}…' : t;
}

/// Owns the Internet Radar: run state, history (max 5 runs), pause/restore of
/// the app's own VPN, and the real per-method tests.
class RadarController extends ChangeNotifier {
  RadarController({
    required this.openvpn,
    required this.embedded,
    required this.freeConfigs,
    RadarNetworkInfo? networkInfo,
    SingBox? singBox,
  })  : _networkInfo = networkInfo ?? NativeBridge.networkInfo,
        _singBox = singBox ?? SingBox.instance;

  final OpenVpnController openvpn;
  final EmbeddedCoresService embedded;
  final FreeConfigsService freeConfigs;
  final RadarNetworkInfo _networkInfo;
  final SingBox _singBox;

  bool _running = false;
  bool _stopping = false;
  bool _lineDown = false;
  int _tasksDone = 0;
  int _tasksTotal = 0;
  int _startedAt = 0;
  RadarRun? _run;
  RadarRun? _runBeforeStart;
  RadarRun? _curRun;
  RadarAbort? _abort;
  Future<void>? _job;
  RadarEndReason _endReason = RadarEndReason.stopped;

  bool _restoring = false;
  String? _restoringLabel;

  List<RadarRun> _history = [];
  int _lastSave = 0;

  RadarLine? _line;
  _Heartbeat? _hb;
  _NetGuard? _guard;
  _PausedVpn? _paused;
  bool _ownTunActive = false;
  bool _speedActive = false;
  bool _cellular = false;
  Future<void> _speedChain = Future<void>.value();

  bool get running => _running;
  bool get stopping => _stopping;
  bool get lineDown => _lineDown;
  int get tasksDone => _tasksDone;
  int get tasksTotal => _tasksTotal;
  int get startedAt => _startedAt;
  RadarRun? get run => _run;
  bool get restoring => _restoring;
  String? get restoringLabel => _restoringLabel;

  /// Finished runs, newest first (max [kRadarHistoryMax]).
  List<RadarRun> get history => List<RadarRun>.unmodifiable(_history);

  /// The run in progress (or the last one finished); null before any run.
  bool get hasHistory => _history.isNotEmpty;

  /// Loads saved runs, closes a run the app was killed in the middle of and
  /// shows this network's latest (else the latest at all).
  Future<void> init() async {
    await _loadHistory();
    if (!_running) {
      var changed = false;
      final fixed = <RadarRun>[];
      for (final r in _history) {
        if (r.finishedAt == null) {
          fixed.add(
            closeRadarRun(r, RadarEndReason.interrupted, interrupted: true),
          );
          changed = true;
        } else {
          fixed.add(r);
        }
      }
      if (changed) {
        _history = fixed;
        await _persistHistory();
      }
      final snap = await radarLineSnapshot(networkInfo: _networkInfo);
      _run = _latestFor(snap.netKey) ?? _latest();
    }
    _notify();
  }

  RadarRun? _latest() => _history.isEmpty ? null : _history.first;

  RadarRun? _latestFor(String netKey) {
    for (final r in _history) {
      if (r.netKey == netKey && r.finishedAt != null) return r;
    }
    return null;
  }

  Future<void> _loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_kRadarPrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      final list = decoded is Map ? decoded['runs'] : decoded;
      if (list is! List) return;
      final runs = <RadarRun>[];
      for (final rawRun in list.whereType<Map>()) {
        try {
          final r = RadarRun.fromJson(Map<String, dynamic>.from(rawRun));
          if (r.id.isNotEmpty) runs.add(r);
        } catch (_) {}
      }
      runs.sort((a, b) => b.startedAt.compareTo(a.startedAt));
      _history = runs.take(kRadarHistoryMax).toList();
    } catch (_) {
      _history = [];
    }
  }

  Future<void> _persistHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _kRadarPrefsKey,
        jsonEncode({
          'v': 1,
          'runs': _history.map((r) => r.toJson()).toList(growable: false),
        }),
      );
    } catch (_) {
      // History is a convenience; a failed write must never break a run.
    }
  }

  /// Shows another stored run (history), only while nothing runs.
  void show(RadarRun run) {
    if (_running) return;
    _run = run;
    _notify();
  }

  /// History counts (worked, tested) for [netKey] over earlier finished runs.
  Map<String, ({int ok, int runs})> historyFor(
    String netKey, {
    String? excludeRunId,
  }) =>
      radarHistoryOf(_history, netKey, excludeRunId: excludeRunId);

  // ---- starting ------------------------------------------------------------

  bool _ourVpnActive() =>
      openvpn.isActive || embedded.isActive || _singBox.status.isActive;

  String _embeddedLabel() {
    final k = embedded.connectedKind ?? embedded.kind;
    return k?.homeName ?? 'VPN داخلی';
  }

  /// What stands in the way of starting a run right now.
  Future<RadarCheck> check() async {
    if (_running) return RadarCheck.scanning;
    if (_restoring) return RadarCheck.ourVpn(_restoringLabel ?? 'VPN');
    if (openvpn.isActive) {
      return RadarCheck.ourVpn(openvpn.activeProfile?.name ?? 'OpenVPN');
    }
    if (embedded.isActive) return RadarCheck.ourVpn(_embeddedLabel());
    if (_singBox.status.isActive) {
      SingBoxServerConfig? active;
      try {
        active = await _singBox.getActiveServerConfig();
      } catch (_) {}
      return RadarCheck.ourVpn(active?.name ?? 'سرور فعال');
    }
    final snap = await radarLineSnapshot(networkInfo: _networkInfo);
    if (snap.vpnActive) return RadarCheck.foreignVpn;
    if (!snap.online) return RadarCheck.offline;
    return RadarCheck.ok;
  }

  /// Starts a run. [resume] continues an earlier run on the same network (only
  /// what it did not finish); [only] limits the run to some methods (a
  /// «دوباره تست کن»). Returns false when a run cannot start (busy, restoring,
  /// own VPN up without [pauseApproved]).
  bool start({
    RadarRun? resume,
    Set<String>? only,
    bool pauseApproved = false,
  }) {
    if (_running || _restoring) return false;
    if (_ourVpnActive() && !pauseApproved) return false;
    _running = true;
    _stopping = false;
    _lineDown = false;
    _tasksDone = 0;
    _tasksTotal = 0;
    _startedAt = DateTime.now().millisecondsSinceEpoch;
    _endReason = RadarEndReason.stopped;
    _abort = RadarAbort();
    _curRun = null;
    _paused = null;
    _ownTunActive = false;
    _speedActive = false;
    _runBeforeStart = _run;
    _run = resume;
    _notify();
    _job = _execute(resume: resume, only: only, pauseApproved: pauseApproved);
    return true;
  }

  void stop([RadarEndReason reason = RadarEndReason.stopped]) {
    if (!_running || _stopping) return;
    _endReason = reason;
    _stopping = true;
    _abort?.abort();
    _notify();
  }

  /// Stops (default) and waits until the run, its cleanup and any reconnect
  /// of the paused VPN have finished.
  Future<void> stopAndWait([RadarEndReason reason = RadarEndReason.stopped]) async {
    stop(reason);
    await waitIdle();
  }

  /// Completes when the current run (including cleanup/restore) is over.
  Future<void> waitIdle() async {
    final j = _job;
    if (j != null) {
      try {
        await j;
      } catch (_) {}
    }
  }

  /// The whole of one method again, the rest of the run as it was.
  Future<bool> retest(String methodId, {bool pauseApproved = false}) async {
    if (_running || _restoring) return false;
    final run = _run;
    final snap = await radarLineSnapshot(networkInfo: _networkInfo);
    if (run != null &&
        run.finishedAt != null &&
        run.netKey.isNotEmpty &&
        run.netKey == snap.netKey) {
      final methods = Map<String, RadarMethodResult>.of(run.methods)
        ..remove(methodId);
      return start(
        resume: run.copyWith(methods: methods),
        only: {methodId},
        pauseApproved: pauseApproved,
      );
    }
    return start(only: {methodId}, pauseApproved: pauseApproved);
  }

  /// Pauses the app's own connection and waits until the phone is on its bare
  /// line again. Own OpenVPN first (it has no local proxy), then embedded
  /// (which also owns sing-box's TUN), then a plain sing-box server.
  Future<_PausedVpn?> _pauseOwn(RadarAbort abort) async {
    if (openvpn.isActive) {
      final p = openvpn.activeProfile;
      final label = p?.name ?? 'OpenVPN';
      try {
        await openvpn.disconnect();
      } catch (_) {}
      await _waitUntil(() => !openvpn.isActive, 8000, abort: abort);
      return _PausedVpn(openvpnProfile: p, label: label);
    }
    if (embedded.isActive) {
      final kind = embedded.connectedKind ?? embedded.kind;
      final label = kind?.homeName ?? 'VPN داخلی';
      try {
        await embedded.disconnect();
      } catch (_) {}
      await _waitUntil(() => !embedded.isActive, 12000, abort: abort);
      return _PausedVpn(embeddedKind: kind, label: label);
    }
    if (_singBox.status.isActive) {
      SingBoxServerConfig? active;
      try {
        active = await _singBox.getActiveServerConfig();
      } catch (_) {}
      final label = active?.name ?? 'سرور فعال';
      try {
        await _singBox.disconnect();
      } catch (_) {}
      await _waitUntil(() => !_singBox.status.isActive, 8000, abort: abort);
      return _PausedVpn(singboxServer: active, label: label);
    }
    return null;
  }

  Future<void> _waitBareLine(RadarAbort abort, int timeoutMs) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (!abort.aborted) {
      final snap = await radarLineSnapshot(networkInfo: _networkInfo);
      if (!snap.vpnActive) return;
      if (DateTime.now().isAfter(deadline)) return;
      try {
        await radarSleep(200, abort);
      } on RadarAborted {
        return;
      }
    }
  }

  // ---- the run -------------------------------------------------------------

  Future<void> _execute({
    RadarRun? resume,
    Set<String>? only,
    bool pauseApproved = false,
  }) async {
    final abort = _abort!;
    RadarRun? closed;
    try {
      if (_ourVpnActive()) {
        if (!pauseApproved) {
          _endReason = RadarEndReason.vpnStarted;
          return;
        }
        _paused = await _pauseOwn(abort);
      }
      if (abort.aborted) return;
      if (_paused != null || _ourVpnActive()) {
        await _waitBareLine(abort, 10000);
        if (abort.aborted) return;
      }
      final snap = await radarLineSnapshot(networkInfo: _networkInfo);
      if (abort.aborted) return;
      if (snap.vpnActive) {
        _endReason = RadarEndReason.vpnStarted;
        return;
      }
      if (!snap.online) {
        _endReason = RadarEndReason.lineDown;
        return;
      }
      _cellular = snap.cellular;
      try {
        freeConfigs.cancelForConnection();
      } catch (_) {}

      // History first: what worked on this network before is tried first, so
      // the first healthy answer comes quickly; then the registry's order.
      final hist = historyFor(
        snap.netKey,
        excludeRunId: resume?.id,
      );

      // The plan: every registered method gets a row; the ones that cannot run
      // are answered now.
      final planned = <_Planned>[];
      final methods = <String, RadarMethodResult>{};
      final base = resume != null && resume.netKey == snap.netKey ? resume : null;
      final baseMethods = base?.methods ?? const <String, RadarMethodResult>{};
      for (var index = 0; index < kRadarMethods.length; index++) {
        final info = kRadarMethods[index];
        final id = info.id;
        final prev = baseMethods[id];
        if (only != null && !only.contains(id)) {
          if (prev != null) methods[id] = prev;
          continue;
        }
        final ready = await _readiness(id, snap);
        if (!ready.isReady) {
          methods[id] = RadarMethodResult(
            id: id,
            status: ready.status!,
            reason: ready.reason,
            updatedAt: DateTime.now().millisecondsSinceEpoch,
          );
          continue;
        }
        final ordered = ready.variants;
        final kept = (prev?.variants ?? const <RadarVariantResult>[])
            .where(
              (v) =>
                  v.status.finished &&
                  v.status != RadarStatus.cancelled &&
                  v.status != RadarStatus.inconclusive,
            )
            .toList(growable: false);
        final keptIds = kept.map((v) => v.id).toSet();
        final todo = ordered
            .where((v) => !keptIds.contains(v.id))
            .toList(growable: false);
        final pending = todo.length;
        final variants = <RadarVariantResult>[...kept];
        final aggregate = radarAggregate(variants, pending);
        final reason = _reasonOf(variants, pending);
        methods[id] = RadarMethodResult(
          id: id,
          status: aggregate,
          reason: reason,
          variants: variants,
          pending: pending,
          updatedAt: DateTime.now().millisecondsSinceEpoch,
        );
        if (pending > 0) planned.add(_Planned(info, todo, index));
      }
      planned.sort((a, b) {
        double ratio(_Planned p) {
          final h = hist[p.adapter.id];
          if (h == null || h.runs <= 0) return 0.0;
          return h.ok / h.runs;
        }

        final c = ratio(b).compareTo(ratio(a));
        if (c != 0) return c;
        return a.index.compareTo(b.index);
      });

      final now = DateTime.now().millisecondsSinceEpoch;
      final run0 = base != null
          ? RadarRun(
              id: base.id,
              netKey: base.netKey,
              netLabel: base.netLabel,
              startedAt: base.startedAt,
              line: base.line,
              methods: methods,
              pausedLabel: _paused?.label ?? base.pausedLabel,
              restored: false,
            )
          : RadarRun(
              id: 'r${now.toRadixString(36)}',
              netKey: snap.netKey,
              netLabel: snap.label,
              startedAt: now,
              line: snap.facts,
              methods: methods,
              pausedLabel: _paused?.label,
            );
      _curRun = run0;
      _run = run0;
      _syncHistory(run0);
      final variantsTodo = planned.fold<int>(0, (n, p) => n + p.variants.length);
      // + the line diagnosis and the line's own direct speed sample.
      _tasksTotal = variantsTodo + 2;
      _tasksDone = 0;
      _startedAt = now;
      _save(force: true);
      _notify();

      final line = RadarLine(
        snapshot: snap,
        onUpdate: _updateLine,
        abort: abort,
      );
      _line = line;
      final hb = _Heartbeat(
        abort: abort,
        onChange: (down) {
          _lineDown = down;
          _notify();
        },
        onLineDown: () {
          if (!_stopping) stop(RadarEndReason.lineDown);
        },
        suspended: () => _ownTunActive || _speedActive || _stopping,
      );
      _hb = hb;
      final guard = _NetGuard(
        netKey: snap.netKey,
        networkInfo: _networkInfo,
        abort: abort,
        suspended: () => _ownTunActive || _stopping,
        onVpnStarted: () {
          if (!_stopping) stop(RadarEndReason.vpnStarted);
        },
        onNetworkChanged: () {
          if (!_stopping) stop(RadarEndReason.networkChanged);
        },
      );
      _guard = guard;
      unawaited(hb.run());
      unawaited(guard.run());

      final diag = () async {
        try {
          await line.run();
        } catch (_) {
          // A failed light probe is left as "not measured".
        }
        if (!abort.aborted) _tick();
      }();
      // Give the future a listener right away so an error can never escape.
      unawaited(diag.catchError((Object _) {}));

      await _runPass(planned, quick: true, abort: abort);
      if (abort.aborted) throw const RadarAborted();
      await Future.any<void>([diag, abort.whenAborted]);
      if (abort.aborted) throw const RadarAborted();

      // SPEED: the methods were already sampled while each was up (one
      // download at a time); take the line's own short sample now that the
      // light probes are done and the heartbeat is quiet.
      await _speedRound(abort);
      if (abort.aborted) throw const RadarAborted();

      // DEEP pass: every other variant. Each method has one variant today, so
      // this only settles the method rows.
      await _runPass(planned, quick: false, abort: abort);
      if (abort.aborted) throw const RadarAborted();

      _endReason = RadarEndReason.done;
    } on RadarAborted {
      // The reason was set by whoever aborted (stop, guard or heartbeat).
    } catch (_) {
      if (!abort.aborted) _endReason = RadarEndReason.interrupted;
    } finally {
      hbSafeStop();
      guardSafeStop();
      _line = null;
      _ownTunActive = false;
      _speedActive = false;
      final finished = _curRun;
      if (finished != null) {
        final wasRunning = _running;
        closed = closeRadarRun(
          finished,
          _endReason,
          interrupted:
              _endReason == RadarEndReason.interrupted && wasRunning,
        );
        _curRun = closed;
        _run = closed;
        _syncHistory(closed);
        _save(force: true);
      } else {
        // The run ended before a run row existed (offline, foreign VPN, ...):
        // keep showing what was on screen before.
        _run ??= _runBeforeStart;
      }
      _finishState();
      final paused = _paused;
      _paused = null;
      if (paused != null) {
        final restored = await _restorePaused(paused);
        if (restored && closed != null) {
          final updated = closed.copyWith(restored: true);
          closed = updated;
          if (_run?.id == updated.id) _run = updated;
          _syncHistory(updated);
          _save(force: true);
          _notify();
        }
      }
    }
  }

  void hbSafeStop() {
    _hb?.stop();
    _hb = null;
  }

  void guardSafeStop() {
    _guard?.stop();
    _guard = null;
  }

  void _finishState() {
    _running = false;
    _stopping = false;
    _lineDown = false;
    _abort = null;
    _curRun = null;
    _notify();
  }

  Future<bool> _restorePaused(_PausedVpn p) async {
    _restoring = true;
    _restoringLabel = p.label;
    _notify();
    var ok = false;
    try {
      if (p.openvpnProfile != null) {
        final prof = p.openvpnProfile!;
        if (openvpn.ready &&
            openvpn.profiles.any((x) => x.id == prof.id) &&
            !openvpn.isActive) {
          await openvpn.connectProfile(prof);
          await _waitUntil(
            () =>
                openvpn.isConnected ||
                openvpn.stage == VPNStage.denied ||
                openvpn.stage == VPNStage.error ||
                openvpn.stage == VPNStage.auth_failed,
            25000,
          );
          ok = openvpn.isConnected;
        }
      } else if (p.embeddedKind != null) {
        final kind = p.embeddedKind!;
        if (embedded.isAvailable(kind) && !embedded.isActive) {
          await embedded.connect(kind);
          ok = embedded.isConnected && embedded.kind == kind;
        }
      } else if (p.singboxServer != null) {
        final server = p.singboxServer!;
        try {
          await _singBox.requestNotificationPermission();
        } catch (_) {}
        if (!_singBox.status.isActive) {
          await _singBox.connectToServer(
            server,
            timeout: const Duration(seconds: 45),
          );
        }
        ok = _singBox.status.isActive;
      }
    } catch (_) {
      ok = false;
    }
    _restoring = false;
    _restoringLabel = null;
    _notify();
    return ok;
  }

  // ---- readiness -----------------------------------------------------------

  Future<_Readiness> _readiness(String methodId, LineSnapshot snap) async {
    _Readiness embeddedReady(EmbeddedCoreKind kind, String variantId) {
      if (!embedded.isAvailable(kind)) {
        return _Readiness.notReady(
          RadarStatus.notApplicable,
          embedded.unavailableMessageFor(kind),
        );
      }
      return _Readiness.ready([
        _RadarVariantDef(
          methodId: methodId,
          id: variantId,
          label: kind.shortName,
          path: _RadarPath.embedded,
          embeddedKind: kind,
        ),
      ]);
    }

    switch (methodId) {
      case 'warp':
        return embeddedReady(EmbeddedCoreKind.warp, 'warp');
      case 'psiphon':
        return embeddedReady(EmbeddedCoreKind.psiphon, 'psiphon');
      case 'tor':
        return embeddedReady(EmbeddedCoreKind.tor, 'tor');
      case 'geph':
        return embeddedReady(EmbeddedCoreKind.geph, 'geph');
      case 'lantern':
        return embeddedReady(EmbeddedCoreKind.lantern, 'lantern');
      case 'urnetwork':
        const k = EmbeddedCoreKind.urnetwork;
        if (!embedded.isAvailable(k)) {
          return _Readiness.notReady(
            RadarStatus.notApplicable,
            embedded.unavailableMessageFor(k),
          );
        }
        var hasAccount = false;
        try {
          final info = await NativeBridge.urnetworkAccountInfo();
          hasAccount = info?['hasAccount'] == true;
        } catch (_) {}
        if (!hasAccount) {
          return const _Readiness.notReady(
            RadarStatus.needsSetup,
            'حساب URnetwork روی این گوشی ساخته نشده است. در تب «سرویس‌ها» بعد از پذیرش قوانین URnetwork حساب فوری بساز یا با عبارت بازیابی وارد شو.',
          );
        }
        return const _Readiness.ready([
          _RadarVariantDef(
            methodId: 'urnetwork',
            id: 'urnetwork',
            label: 'URnetwork',
            path: _RadarPath.embedded,
            embeddedKind: EmbeddedCoreKind.urnetwork,
          ),
        ]);
      case 'singbox':
        SingBoxServerConfig? server;
        try {
          server = await _singBox.getActiveServerConfig();
        } catch (_) {}
        if (server == null) {
          return const _Readiness.notReady(
            RadarStatus.needsSetup,
            'سرور فعالی انتخاب نشده است؛ از صفحهٔ اصلی یک کانفیگ اضافه یا سرور فعال را انتخاب کن.',
          );
        }
        return _Readiness.ready([
          _RadarVariantDef(
            methodId: 'singbox',
            id: 'singbox',
            label: server.name,
            path: _RadarPath.singbox,
            server: server,
          ),
        ]);
      case 'openvpn':
        if (!openvpn.ready) {
          return const _Readiness.notReady(
            RadarStatus.failed,
            'موتور OpenVPN آماده نیست.',
          );
        }
        final profile = openvpn.activeProfile ??
            (openvpn.profiles.isEmpty ? null : openvpn.profiles.first);
        if (profile == null) {
          return const _Readiness.notReady(
            RadarStatus.needsSetup,
            'هنوز فایل .ovpn به برنامه اضافه نکرده‌ای؛ از تب «سرویس‌ها» → OpenVPN یک پروفایل اضافه کن.',
          );
        }
        return _Readiness.ready([
          _RadarVariantDef(
            methodId: 'openvpn',
            id: 'openvpn',
            label: profile.name,
            path: _RadarPath.openvpn,
            profile: profile,
          ),
        ]);
    }
    return const _Readiness.notReady(RadarStatus.upcoming, 'به‌زودی');
  }

  // ---- state helpers -------------------------------------------------------

  void _notify() {
    notifyListeners();
  }

  void _tick([int n = 1]) {
    final next = _tasksDone + n;
    _tasksDone = next > _tasksTotal ? _tasksTotal : next;
    _notify();
  }

  void _syncHistory(RadarRun run) {
    final list = _history.where((r) => r.id != run.id).toList();
    list.insert(0, run);
    if (list.length > kRadarHistoryMax) {
      list.removeRange(kRadarHistoryMax, list.length);
    }
    _history = list;
  }

  void _save({bool force = false}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (!force && now - _lastSave < 400) return;
    _lastSave = now;
    unawaited(_persistHistory());
  }

  void _setRun(RadarRun r, {bool forceSave = false}) {
    _curRun = r;
    if (!_running) return;
    _run = r;
    _syncHistory(r);
    _save(force: forceSave);
    _notify();
  }

  void _updateLine(LineFacts Function(LineFacts) change) {
    final run = _curRun;
    if (run == null || !_running) return;
    _setRun(run.copyWith(line: change(run.line)));
  }

  void _method(String id, RadarMethodResult Function(RadarMethodResult) f) {
    final run = _curRun;
    if (run == null) return;
    final m = run.methods[id] ?? RadarMethodResult(id: id);
    final updated = f(m).copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    final methods = Map<String, RadarMethodResult>.of(run.methods);
    methods[id] = updated;
    _setRun(run.copyWith(methods: methods));
  }

  void _kitStep(String id, RadarStep step, String? note) {
    _method(id, (m) {
      final st =
          (m.status.finished && m.status.healthy) ? m.status : RadarStatus.checking;
      return m.copyWith(
        status: st,
        step: step,
        stepNote: note,
        clearStepNote: note == null,
      );
    });
  }

  String? _reasonOf(List<RadarVariantResult> variants, int pending) {
    final best = radarRepresentative(variants);
    if (best == null) return null;
    if (radarAggregate(variants, pending) == RadarStatus.waiting &&
        variants.isNotEmpty) {
      return 'حالت اول نتیجه نداد؛ بقیهٔ حالت‌ها در بررسی کامل';
    }
    return best.reason;
  }

  void _record(_Planned p, RadarVariantResult r) {
    final id = p.adapter.id;
    _method(id, (m) {
      final variants = <RadarVariantResult>[
        ...m.variants.where((v) => v.id != r.id),
        r,
      ];
      final pending = m.pending > 0 ? m.pending - 1 : 0;
      final status = radarAggregate(variants, pending);
      final reason = _reasonOf(variants, pending);
      return m.copyWith(
        variants: variants,
        pending: pending,
        status: status,
        reason: reason,
        clearReason: reason == null,
      );
    });
    _save(force: true);
    _tick();
  }

  void _finishMethod(String id) {
    _method(id, (m) {
      final st = radarAggregate(m.variants, m.pending);
      final reason = _reasonOf(m.variants, m.pending);
      return m.copyWith(
        status: st,
        step: null,
        clearStep: true,
        stepNote: null,
        clearStepNote: true,
        reason: reason,
        clearReason: reason == null,
      );
    });
  }

  // ---- running methods -----------------------------------------------------

  Future<void> _runPass(
    List<_Planned> planned, {
    required bool quick,
    required RadarAbort abort,
  }) async {
    for (final p in planned) {
      if (abort.aborted) return;
      await _runMethod(p, quick: quick, abort: abort);
    }
  }

  Future<void> _runMethod(
    _Planned p, {
    required bool quick,
    required RadarAbort abort,
  }) async {
    final id = p.adapter.id;
    final done = (_curRun?.methods[id]?.variants ?? const <RadarVariantResult>[])
        .map((v) => v.id)
        .toSet();
    final todo = p.variants
        .where((v) => !done.contains(v.id) && (!quick || v.quick))
        .toList(growable: false);
    if (todo.isEmpty) {
      if (!abort.aborted) _finishMethod(id);
      return;
    }
    for (final v in todo) {
      if (abort.aborted) return;
      final r = await _runVariant(p, v, abort);
      if (abort.aborted) {
        if (r.status.healthy) _record(p, r);
        return;
      }
      _record(p, r);
    }
    if (!abort.aborted) _finishMethod(id);
  }

  /// One variant, retried once if the line itself went away while it ran (a
  /// line outage is never a method's failure).
  Future<RadarVariantResult> _runVariant(
    _Planned p,
    _RadarVariantDef v,
    RadarAbort abort,
  ) async {
    final hb = _hb;
    for (var attempt = 0; attempt < 2; attempt++) {
      if (abort.aborted) {
        return RadarVariantResult(
          id: v.id,
          label: v.label,
          fam: v.fam,
          status: RadarStatus.cancelled,
          reason: 'لغو شد',
          at: DateTime.now().millisecondsSinceEpoch,
        );
      }
      final downBefore = hb?.downEvents ?? 0;
      final r = await _attemptVariant(p, v, abort);
      if (abort.aborted) return r;
      final troubled =
          hb != null && (hb.downEvents != downBefore || hb.down);
      if (r.status.healthy || !troubled || attempt == 1) return r;
      _method(p.adapter.id, (m) {
        return m.copyWith(
          status: (m.status.finished && m.status.healthy)
              ? m.status
              : RadarStatus.checking,
          stepNote: 'اینترنت قطع شد؛ صبر تا برگردد…',
        );
      });
      final up = await hb.awaitUp(60000, abort);
      if (abort.aborted) return r;
      if (!up) {
        if (!_stopping) stop(RadarEndReason.lineDown);
        return r;
      }
    }
    return RadarVariantResult(
      id: v.id,
      label: v.label,
      fam: v.fam,
      status: RadarStatus.inconclusive,
      at: DateTime.now().millisecondsSinceEpoch,
    );
  }

  RadarVariantResult _variantResult(
    _Planned p,
    _RadarVariantDef v,
    RadarStatus status,
    String? reason, {
    RadarStep? at,
    RadarNumbers numbers = const RadarNumbers(),
  }) =>
      RadarVariantResult(
        id: v.id,
        label: v.label,
        fam: v.fam,
        status: status,
        reason: reason,
        failedAt: at,
        numbers: numbers,
        at: DateTime.now().millisecondsSinceEpoch,
        full: true,
      );

  Future<RadarVariantResult> _attemptVariant(
    _Planned p,
    _RadarVariantDef v,
    RadarAbort abort,
  ) async {
    final methodId = p.adapter.id;
    var step = RadarStep.preparing;
    _kitStep(methodId, step, v.label);
    try {
      switch (v.path) {
        case _RadarPath.embedded:
          step = RadarStep.connecting;
          _kitStep(methodId, step, null);
          final kind = v.embeddedKind!;
          final t0 = DateTime.now().millisecondsSinceEpoch;
          final res = await embedded.startCoreForTest(
            kind,
            cancelled: () => abort.aborted || _stopping,
          );
          if (!res.ok) {
            final code = res.code ?? '';
            final reason = res.message ?? 'اتصال برقرار نشد.';
            if (code == 'cancelled') {
              return _variantResult(
                p,
                v,
                RadarStatus.cancelled,
                reason,
                at: step,
              );
            }
            if (code == 'unavailable' ||
                code == 'cpu_unsupported' ||
                code.startsWith('missing_')) {
              return _variantResult(
                p,
                v,
                RadarStatus.notApplicable,
                reason,
                at: step,
              );
            }
            if (code == 'urnetwork_no_account' ||
                code == 'urnetwork_logged_out') {
              return _variantResult(
                p,
                v,
                RadarStatus.needsSetup,
                reason,
                at: step,
              );
            }
            if (code == 'busy') {
              return _variantResult(
                p,
                v,
                RadarStatus.inconclusive,
                reason,
                at: step,
              );
            }
            return _variantResult(p, v, RadarStatus.failed, reason, at: step);
          }
          try {
            if (abort.aborted) {
              return _variantResult(
                p,
                v,
                RadarStatus.cancelled,
                'لغو شد',
                at: step,
              );
            }
            step = RadarStep.measuring;
            _kitStep(methodId, step, null);
            return await _measure(p, v, res.port, t0, step, abort);
          } finally {
            try {
              await embedded.stopCoreForTest();
            } catch (_) {}
          }
        case _RadarPath.singbox:
          step = RadarStep.connecting;
          _kitStep(methodId, step, null);
          final server = v.server;
          if (server == null) {
            return _variantResult(
              p,
              v,
              RadarStatus.needsSetup,
              'سرور فعالی انتخاب نشده است.',
              at: step,
            );
          }
          final port = await _freeLocalPort();
          if (port == null) {
            return _variantResult(
              p,
              v,
              RadarStatus.failed,
              'پورت محلی خالی برای تست پیدا نشد.',
              at: step,
            );
          }
          if (abort.aborted) {
            return _variantResult(
              p,
              v,
              RadarStatus.cancelled,
              'لغو شد',
              at: step,
            );
          }
          final t0 = DateTime.now().millisecondsSinceEpoch;
          var connected = false;
          try {
            try {
              await _singBox.connect(
                server.config,
                rules: const SingBoxRoutingRules(),
                options: SingBoxConfigOptions(
                  inboundMode: SingBoxInboundMode.proxyOnly,
                  localProxy: SingBoxLocalProxy(
                    listen: '127.0.0.1',
                    port: port,
                  ),
                ),
                applyRules: _isFullSingBoxConfig(server.config),
                requestPermission: false,
                waitUntilConnected: true,
                timeout: const Duration(seconds: 45),
              );
              connected = true;
            } on SingBoxPermissionException {
              return _variantResult(
                p,
                v,
                RadarStatus.failed,
                'اجازهٔ VPN داده نشد. برای تست باید پنجرهٔ اجازهٔ اندروید را تأیید کنی.',
                at: step,
              );
            } on SingBoxUnsupportedException catch (e) {
              return _variantResult(
                p,
                v,
                RadarStatus.notApplicable,
                _short('هستهٔ sing-box این نسخه حالت تست بدون VPN را پشتیبانی نمی‌کند: ${e.message}'),
                at: step,
              );
            } on SingBoxCancelledException {
              return _variantResult(
                p,
                v,
                RadarStatus.cancelled,
                'لغو شد',
                at: step,
              );
            } on SingBoxException catch (e) {
              return _variantResult(
                p,
                v,
                RadarStatus.failed,
                _short(e.message),
                at: step,
              );
            } catch (e) {
              return _variantResult(
                p,
                v,
                RadarStatus.failed,
                _short('$e'),
                at: step,
              );
            }
            if (abort.aborted) {
              return _variantResult(
                p,
                v,
                RadarStatus.cancelled,
                'لغو شد',
                at: step,
              );
            }
            step = RadarStep.measuring;
            _kitStep(methodId, step, null);
            return await _measure(p, v, port, t0, step, abort);
          } finally {
            if (connected) {
              try {
                await _singBox.disconnect();
              } catch (_) {}
            }
            await _waitUntil(() => !_singBox.status.isActive, 8000);
          }
        case _RadarPath.openvpn:
          step = RadarStep.connecting;
          _kitStep(methodId, step, null);
          final profile = v.profile;
          if (profile == null) {
            return _variantResult(
              p,
              v,
              RadarStatus.needsSetup,
              'فایل OpenVPN انتخاب نشده است.',
              at: step,
            );
          }
          if (!openvpn.profiles.any((x) => x.id == profile.id)) {
            return _variantResult(
              p,
              v,
              RadarStatus.failed,
              'پروفایل OpenVPN پیدا نشد (حذف شده است).',
              at: step,
            );
          }
          if (openvpn.isActive) {
            try {
              await openvpn.disconnect();
            } catch (_) {}
            await _waitUntil(() => !openvpn.isActive, 5000);
          }
          // Writing a TUN of our own: pause the line heartbeat and let the
          // network guard ignore the VPN transport until it is torn down.
          _ownTunActive = true;
          try {
            final t0 = DateTime.now().millisecondsSinceEpoch;
            try {
              await openvpn.connectProfile(profile);
            } catch (e) {
              return _variantResult(
                p,
                v,
                RadarStatus.failed,
                _short('$e'),
                at: step,
              );
            }
            final failure = await _waitOpenVpn(abort, 45000);
            if (abort.aborted) {
              return _variantResult(
                p,
                v,
                RadarStatus.cancelled,
                'لغو شد',
                at: step,
              );
            }
            if (failure != null) {
              return _variantResult(p, v, RadarStatus.failed, failure, at: step);
            }
            if (!openvpn.isConnected) {
              return _variantResult(
                p,
                v,
                RadarStatus.failed,
                'در زمان مقرر وصل نشد.',
                at: step,
              );
            }
            step = RadarStep.measuring;
            _kitStep(methodId, step, null);
            // No local proxy: the probes go straight through the TUN.
            return await _measure(p, v, null, t0, step, abort);
          } finally {
            try {
              await openvpn.disconnect();
            } catch (_) {}
            await _waitUntil(() => !openvpn.isActive, 8000);
            _ownTunActive = false;
          }
      }
    } on RadarAborted {
      return _variantResult(p, v, RadarStatus.cancelled, 'لغو شد', at: step);
    } catch (e) {
      return _variantResult(
        p,
        v,
        RadarStatus.inconclusive,
        'خطای داخلی تست',
        at: step,
      );
    }
  }

  /// Waits for the OpenVPN profile to come up. Returns null when connected, or
  /// the user-facing failure reason.
  Future<String?> _waitOpenVpn(RadarAbort abort, int timeoutMs) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (true) {
      if (abort.aborted) return 'لغو شد.';
      if (openvpn.isConnected) return null;
      final st = openvpn.stage;
      if (st == VPNStage.denied) {
        return 'اجازهٔ VPN داده نشد. برای تست OpenVPN باید پنجرهٔ اجازهٔ اندروید را تأیید کنی.';
      }
      if (st == VPNStage.error || st == VPNStage.auth_failed) {
        final err = openvpn.error?.trim();
        return (err != null && err.isNotEmpty)
            ? _short(err)
            : 'اتصال OpenVPN برقرار نشد.';
      }
      if (st == VPNStage.disconnected) {
        return 'اتصال OpenVPN برقرار نشد.';
      }
      if (DateTime.now().isAfter(deadline)) return 'در زمان مقرر وصل نشد.';
      try {
        await radarSleep(150, abort);
      } on RadarAborted {
        return 'لغو شد.';
      }
    }
  }

  Future<int?> _freeLocalPort() async {
    try {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = s.port;
      await s.close();
      return port;
    } catch (_) {
      return null;
    }
  }

  /// The shared yardstick, through the method's own local port (or straight
  /// through our OpenVPN TUN when [socksPort] is null). Identical for every
  /// method.
  Future<RadarVariantResult> _measure(
    _Planned p,
    _RadarVariantDef v,
    int? socksPort,
    int t0,
    RadarStep step,
    RadarAbort abort,
  ) async {
    final methodId = p.adapter.id;
    final kind = p.adapter.kind;
    final detail = v.path == _RadarPath.singbox || v.path == _RadarPath.openvpn
        ? v.label
        : null;

    RadarVariantResult cancelled() => _variantResult(
          p,
          v,
          RadarStatus.cancelled,
          'لغو شد',
          at: RadarStep.measuring,
        );
    _kitStep(methodId, RadarStep.measuring, 'تأیید عبور داده…');
    // The first request may carry the server's own handshake: one more chance
    // before "no data".
    var first = await radarHttps204(
      socksPort: socksPort,
      timeoutMs: 10000,
      abort: abort,
    );
    if (first == null && !abort.aborted) {
      first = await radarHttps204(
        socksPort: socksPort,
        timeoutMs: 10000,
        abort: abort,
      );
    }
    if (abort.aborted) return cancelled();
    if (first == null) {
      return _variantResult(
        p,
        v,
        RadarStatus.failed,
        'وصل شد ولی داده‌ای رد نشد',
        at: RadarStep.connecting,
        numbers: const RadarNumbers(),
      );
    }
    final connectMs =
        DateTime.now().millisecondsSinceEpoch - t0;

    var filtered = RadarTri.unknown;
    if (kind != RadarMethodKind.antisanction) {
      _kitStep(methodId, RadarStep.measuring, 'باز کردن یوتیوب…');
      // Twice before «باز نشد»: one slow answer on a busy tunnel is not a
      // filtered site.
      var hit = await radarHttps204(
        socksPort: socksPort,
        host: kRadarFilteredHost,
        timeoutMs: 8000,
        abort: abort,
      );
      if (hit == null && !abort.aborted) {
        hit = await radarHttps204(
          socksPort: socksPort,
          host: kRadarFilteredHost,
          timeoutMs: 12000,
          abort: abort,
        );
      }
      if (abort.aborted) return cancelled();
      filtered = hit != null ? RadarTri.yes : RadarTri.no;
    }

    _kitStep(methodId, RadarStep.measuring, 'سنجش تأخیر…');
    final lat = await radarLatencyTrain(
      socksPort: socksPort,
      n: 8,
      timeoutMs: 6000,
      abort: abort,
    );
    if (abort.aborted) return cancelled();

    _kitStep(methodId, RadarStep.measuring, 'سنجش پایداری…');
    final stab = <int?>[];
    for (var i = 0; i < _kStabilityTries; i++) {
      if (i > 0) {
        try {
          await radarSleep(_kStabilityGapMs, abort);
        } on RadarAborted {
          return cancelled();
        }
      }
      final h = await radarHttps204(
        socksPort: socksPort,
        timeoutMs: 8000,
        abort: abort,
      );
      if (abort.aborted) return cancelled();
      stab.add(h?.ms);
    }

    String? country;
    if (kind == RadarMethodKind.tunnel ||
        kind == RadarMethodKind.antisanction) {
      _kitStep(methodId, RadarStep.measuring, 'پرسیدن کشور خروجی…');
      country = await radarExitCountry(
        socksPort: socksPort,
        timeoutMs: 6000,
        abort: abort,
      );
      if (abort.aborted) return cancelled();
    }

    // The speed sample now, while this connection is up: one download at a
    // time, so nothing else on the radar shares the line for it.
    final sampled = p.adapter.evidence == RadarEvidence.data;
    RadarSpeed? speed;
    if (sampled) {
      _kitStep(methodId, RadarStep.measuring, 'نمونهٔ سرعت…');
      final bytes = _cellular ? 512 * 1024 : 1024 * 1024;
      // Keep the heartbeat quiet during throughput, like MLM Scout's
      // exclusive speed sample, so the small probe does not eat the sample.
      _speedActive = true;
      try {
        speed = await _withSpeedLock(
          () => radarDownload(
            socksPort: socksPort,
            url: kRadarSpeedUrl,
            maxBytes: bytes,
            timeoutMs: 20000,
            abort: abort,
          ).timeout(
            const Duration(milliseconds: 25000),
            onTimeout: () => null,
          ),
        );
      } on RadarAborted {
        return cancelled();
      } catch (_) {
        speed = null;
      } finally {
        _speedActive = false;
      }
      if (abort.aborted) return cancelled();
    }

    final stabTimes = stab.whereType<int>().toList(growable: false);
    final firstName = first;
    final nums = RadarNumbers(
      connectMs: connectMs,
      latencyMs: radarMedian(lat) ?? radarMedian(stabTimes) ?? firstName.ms,
      latencyP95Ms: lat.length >= 4 ? radarP95(lat) : null,
      stabilityOk: stabTimes.length,
      stabilityTotal: stab.length,
      mbps: speed?.mbps,
      speedBytes: speed?.bytes,
      speedAttempted: sampled,
      filtered: filtered,
      exitCountry: country,
    );
    final weak = radarWeakness(kind, nums, requireForeignExit: true);
    return RadarVariantResult(
      id: v.id,
      label: v.label,
      fam: v.fam,
      status: weak == null ? RadarStatus.works : RadarStatus.weak,
      reason: weak == null ? null : radarWeaknessText(weak),
      numbers: nums,
      detail: detail,
      at: DateTime.now().millisecondsSinceEpoch,
      full: true,
    );
  }

  Future<T> _withSpeedLock<T>(Future<T> Function() body) {
    final prev = _speedChain;
    final done = Completer<void>();
    _speedChain = done.future;
    return () async {
      try {
        await prev;
        return await body();
      } finally {
        done.complete();
      }
    }();
  }

  /// The line's own short speed sample: taken once per run after the light
  /// probes, with the heartbeat quiet.
  Future<void> _speedRound(RadarAbort abort) async {
    final line = _line;
    if (line == null) return;
    final existing = _curRun?.line.mbps;
    _speedActive = true;
    try {
      if (existing == null) {
        final bytes = _cellular ? 512 * 1024 : 1024 * 1024;
        final v = await _withSpeedLock(() => line.directMbps(bytes));
        if (abort.aborted) return;
        if (v != null) {
          _updateLine((l) => l.copyWith(mbps: v));
        }
      }
    } on RadarAborted {
      return;
    } catch (_) {
      // Leave the direct speed unmeasured rather than guessing.
    } finally {
      _speedActive = false;
    }
    if (!abort.aborted) _tick();
  }

  Future<bool> _waitUntil(
    FutureOr<bool> Function() cond,
    int timeoutMs, {
    RadarAbort? abort,
  }) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (true) {
      bool ok;
      try {
        ok = await cond();
      } catch (_) {
        ok = false;
      }
      if (ok) return true;
      if (abort?.aborted ?? false) return false;
      if (DateTime.now().isAfter(deadline)) return false;
      try {
        if (abort != null) {
          await radarSleep(120, abort);
        } else {
          await Future<void>.delayed(const Duration(milliseconds: 120));
        }
      } on RadarAborted {
        return false;
      }
    }
  }
}
