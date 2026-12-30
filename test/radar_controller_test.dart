import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openvpn_flutter/openvpn_flutter.dart' show VPNStage;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:takvpn/services/embedded_cores_service.dart';
import 'package:takvpn/services/free_configs_service.dart';
import 'package:takvpn/services/openvpn_controller.dart';
import 'package:takvpn/services/radar/radar_controller.dart';
import 'package:takvpn/services/radar/radar_models.dart';
import 'package:takvpn/services/radar/socks_relay.dart';

const _prefsKey = 'takvpn_radar_runs_v1';

RadarVariantResult _variant(
  String id,
  RadarStatus status, {
  String? reason,
  RadarStep? failedAt,
  RadarNumbers numbers = const RadarNumbers(),
}) =>
    RadarVariantResult(
      id: id,
      label: id,
      status: status,
      reason: reason,
      failedAt: failedAt,
      numbers: numbers,
      at: 10,
    );

RadarMethodResult _method(
  String id,
  RadarStatus status, {
  String? reason,
  List<RadarVariantResult> variants = const [],
  int pending = 0,
  RadarStep? step,
  String? stepNote,
}) =>
    RadarMethodResult(
      id: id,
      status: status,
      reason: reason,
      variants: variants,
      pending: pending,
      step: step,
      stepNote: stepNote,
      updatedAt: 50,
    );

RadarRun _run(
  String id,
  String netKey, {
  int startedAt = 100,
  int? finishedAt = 200,
  Map<String, RadarMethodResult> methods = const {},
  String? pausedLabel,
  bool restored = false,
  LineFacts line = const LineFacts(netType: 'cell', operator: 'MCI'),
}) =>
    RadarRun(
      id: id,
      netKey: netKey,
      netLabel: netKey,
      startedAt: startedAt,
      finishedAt: finishedAt,
      end: finishedAt == null ? null : RadarEndReason.done,
      line: line,
      methods: methods,
      pausedLabel: pausedLabel,
      restored: restored,
    );

class _Harness {
  _Harness({
    Map<String, dynamic>? info,
    Future<Map<String, dynamic>?> Function()? reader,
  }) {
    openvpn = OpenVpnController();
    freeConfigs = FreeConfigsService(openvpn: openvpn, onServersChanged: () {});
    embedded = EmbeddedCoresService(
      openvpn: openvpn,
      freeConfigs: freeConfigs,
      onServersChanged: () {},
    );
    radar = RadarController(
      openvpn: openvpn,
      embedded: embedded,
      freeConfigs: freeConfigs,
      networkInfo: reader ?? () async => info,
    );
  }

  late final OpenVpnController openvpn;
  late final FreeConfigsService freeConfigs;
  late final EmbeddedCoresService embedded;
  late final RadarController radar;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('closeRadarRun', () {
    test('keeps finished methods untouched when nothing is pending', () {
      final warp = _method(
        'warp',
        RadarStatus.works,
        variants: [_variant('warp', RadarStatus.works)],
      );
      final tor = _method('tor', RadarStatus.failed, reason: 'وصل نشد');
      final psiphon = _method('psiphon', RadarStatus.needsSetup, reason: 'نیاز به حساب');
      final run = _run('r1', 'cell|MCI', methods: {
        'warp': warp,
        'tor': tor,
        'psiphon': psiphon,
      });
      final closed = closeRadarRun(run, RadarEndReason.stopped);
      expect(closed.id, 'r1');
      expect(closed.netKey, 'cell|MCI');
      expect(closed.netLabel, 'cell|MCI');
      expect(closed.startedAt, 100);
      expect(closed.finishedAt, isNotNull);
      expect(closed.finishedAt, greaterThan(0));
      expect(closed.end, RadarEndReason.stopped);
      expect(closed.partial, isTrue);
      expect(identical(closed.methods['warp'], warp), isTrue);
      expect(identical(closed.methods['tor'], tor), isTrue);
      expect(identical(closed.methods['psiphon'], psiphon), isTrue);

      final done = closeRadarRun(run, RadarEndReason.done);
      expect(done.end, RadarEndReason.done);
      expect(done.partial, isFalse);
    });

    test('cancels unfinished methods on a normal stop', () {
      final run = _run(
        'r2',
        'wifi|',
        pausedLabel: 'WARP',
        restored: true,
        methods: {
          'warp': _method(
            'warp',
            RadarStatus.checking,
            pending: 1,
            step: RadarStep.measuring,
            stepNote: 'سنجش تأخیر…',
            variants: [
              _variant('a', RadarStatus.checking),
              _variant('b', RadarStatus.failed, reason: 'بسته'),
            ],
          ),
          'psiphon': _method('psiphon', RadarStatus.waiting),
          'singbox': _method(
            'singbox',
            RadarStatus.checking,
            reason: 'کند',
            pending: 1,
            step: RadarStep.connecting,
            variants: [_variant('sb', RadarStatus.weak, reason: 'کند')],
          ),
          'tor': _method(
            'tor',
            RadarStatus.checking,
            pending: 1,
            step: RadarStep.measuring,
            variants: [_variant('t', RadarStatus.works)],
          ),
          'openvpn': _method(
            'openvpn',
            RadarStatus.failed,
            step: RadarStep.preparing,
            stepNote: 'آماده‌سازی',
          ),
        },
      );
      final closed = closeRadarRun(run, RadarEndReason.stopped);
      expect(closed.pausedLabel, 'WARP');
      expect(closed.restored, isTrue);
      expect(closed.methods, hasLength(5));

      final warp = closed.methods['warp']!;
      expect(warp.status, RadarStatus.cancelled);
      expect(warp.reason, 'لغو شد');
      expect(warp.step, isNull);
      expect(warp.stepNote, isNull);
      expect(warp.variants[0].status, RadarStatus.inconclusive);
      expect(warp.variants[0].reason, 'تست کامل نشد');
      expect(warp.variants[1].status, RadarStatus.failed);
      expect(warp.variants[1].reason, 'بسته');

      final psiphon = closed.methods['psiphon']!;
      expect(psiphon.status, RadarStatus.cancelled);
      expect(psiphon.reason, 'لغو شد');

      final singbox = closed.methods['singbox']!;
      expect(singbox.status, RadarStatus.weak);
      expect(singbox.reason, 'کند');
      expect(singbox.step, isNull);
      expect(singbox.variants.single.status, RadarStatus.weak);

      final tor = closed.methods['tor']!;
      expect(tor.status, RadarStatus.works);
      expect(tor.reason, isNull);
      expect(tor.step, isNull);

      // A "finished" method that still has a live step is not kept as-is.
      final openvpn = closed.methods['openvpn']!;
      expect(openvpn.status, RadarStatus.cancelled);
      expect(openvpn.reason, 'لغو شد');
      expect(openvpn.step, isNull);
    });

    test('each end reason gets its own honest wording', () {
      Map<String, RadarMethodResult> methods() => {
            'warp': _method('warp', RadarStatus.waiting),
          };
      String labelFor(RadarEndReason end, {bool interrupted = false}) {
        final r = closeRadarRun(
          _run('r', 'wifi|', methods: methods()),
          end,
          interrupted: interrupted,
        );
        return r.methods['warp']!.reason!;
      }

      expect(labelFor(RadarEndReason.networkChanged), 'شبکه عوض شد');
      expect(labelFor(RadarEndReason.lineDown), 'اینترنت قطع شد');
      expect(labelFor(RadarEndReason.vpnStarted), 'یک VPN روشن شد');
      expect(labelFor(RadarEndReason.interrupted), 'بررسی نیمه‌کاره ماند');
      expect(labelFor(RadarEndReason.stopped), 'لغو شد');
      expect(labelFor(RadarEndReason.done), 'لغو شد');
      expect(
        labelFor(RadarEndReason.stopped, interrupted: true),
        'بررسی نیمه‌کاره ماند',
      );
    });

    test('interrupted checking work becomes inconclusive, not cancelled', () {
      final run = _run('r3', 'wifi|', methods: {
        'warp': _method(
          'warp',
          RadarStatus.checking,
          pending: 1,
          step: RadarStep.measuring,
          variants: [_variant('w', RadarStatus.checking)],
        ),
        'tor': _method('tor', RadarStatus.checking), // no variants yet
        'geph': _method('geph', RadarStatus.waiting),
        'singbox': _method(
          'singbox',
          RadarStatus.checking,
          reason: 'سرعت کم',
          pending: 1,
          variants: [_variant('s', RadarStatus.weak)],
        ),
      });
      final closed = closeRadarRun(
        run,
        RadarEndReason.interrupted,
        interrupted: true,
      );
      final warp = closed.methods['warp']!;
      expect(warp.status, RadarStatus.inconclusive);
      expect(warp.reason, 'تست کامل نشد');
      expect(warp.step, isNull);
      expect(warp.variants.single.status, RadarStatus.inconclusive);
      expect(warp.variants.single.reason, 'تست کامل نشد');

      // Checking with no variants: inconclusive on an interrupted run.
      final tor = closed.methods['tor']!;
      expect(tor.status, RadarStatus.inconclusive);
      expect(tor.reason, 'تست کامل نشد');

      // Waiting (never started): cancelled with the run's reason.
      final geph = closed.methods['geph']!;
      expect(geph.status, RadarStatus.cancelled);
      expect(geph.reason, 'بررسی نیمه‌کاره ماند');

      // Weak stays weak with its own reason.
      final singbox = closed.methods['singbox']!;
      expect(singbox.status, RadarStatus.weak);
      expect(singbox.reason, 'سرعت کم');
    });

    test('finished method with pending work is re-evaluated from variants', () {
      final run = _run('r4', 'wifi|', methods: {
        'warp': _method(
          'warp',
          RadarStatus.works,
          pending: 1,
          step: RadarStep.measuring,
          stepNote: 'در حال سنجش',
          variants: [_variant('w', RadarStatus.works)],
        ),
        'tor': _method(
          'tor',
          RadarStatus.failed,
          pending: 1,
          variants: [_variant('t', RadarStatus.failed, reason: 'بسته')],
        ),
      });
      final closed = closeRadarRun(run, RadarEndReason.lineDown);
      expect(closed.methods['warp']!.status, RadarStatus.works);
      expect(closed.methods['warp']!.step, isNull);
      expect(closed.methods['warp']!.stepNote, isNull);
      expect(closed.methods['tor']!.status, RadarStatus.cancelled);
      expect(closed.methods['tor']!.reason, 'اینترنت قطع شد');
    });
  });

  group('radarHistoryOf', () {
    final r1 = _run('r1', 'netA', methods: {
      'warp': _method('warp', RadarStatus.works),
      'psiphon': _method('psiphon', RadarStatus.failed),
      'tor': _method('tor', RadarStatus.weak),
      'lantern': _method('lantern', RadarStatus.needsSetup),
      'singbox': _method('singbox', RadarStatus.checking),
      'openvpn': _method('openvpn', RadarStatus.works),
    });
    final r2 = _run('r2', 'netA', methods: {
      'warp': _method('warp', RadarStatus.works),
      'psiphon': _method('psiphon', RadarStatus.failed),
      'tor': _method('tor', RadarStatus.failed),
      'openvpn': _method('openvpn', RadarStatus.needsSetup),
    });
    final r3 = _run('r3', 'netB', methods: {
      'warp': _method('warp', RadarStatus.failed),
      'psiphon': _method('psiphon', RadarStatus.failed),
    });
    final r4 = _run('r4', 'netA', finishedAt: null, methods: {
      'warp': _method('warp', RadarStatus.works),
    });
    final r5 = _run('r5', 'netA', methods: {
      'warp': _method('warp', RadarStatus.weak),
      'psiphon': _method('psiphon', RadarStatus.works),
    });
    final runs = [r1, r2, r3, r4, r5];

    test('counts healthy and failed finished runs on this network only', () {
      final h = radarHistoryOf(runs, 'netA');
      expect(h['warp'], (ok: 2, runs: 3));
      expect(h['psiphon'], (ok: 1, runs: 3));
      expect(h['tor'], (ok: 0, runs: 2));
      expect(h['openvpn'], (ok: 1, runs: 1));
      expect(h.containsKey('lantern'), isFalse);
      expect(h.containsKey('singbox'), isFalse);
      expect(h.containsKey('geph'), isFalse);
    });

    test('excludeRunId drops one run', () {
      final h = radarHistoryOf(runs, 'netA', excludeRunId: 'r1');
      expect(h['warp'], (ok: 1, runs: 2));
      expect(h['psiphon'], (ok: 1, runs: 2));
      expect(h['tor'], (ok: 0, runs: 1));
      expect(h.containsKey('openvpn'), isFalse);
    });

    test('perNet caps how many earlier runs are considered', () {
      final h = radarHistoryOf(runs, 'netA', perNet: 2);
      expect(h['warp'], (ok: 2, runs: 2));
      expect(h['psiphon'], (ok: 0, runs: 2));
      expect(h['tor'], (ok: 0, runs: 2));
      expect(h['openvpn'], (ok: 1, runs: 1));

      final none = radarHistoryOf(runs, 'netA', perNet: 0);
      expect(none, isEmpty);
    });

    test('unknown networks and empty history are empty', () {
      expect(radarHistoryOf(runs, 'netC'), isEmpty);
      expect(radarHistoryOf(const [], 'netA'), isEmpty);
    });
  });

  group('radarSleep', () {
    test('waits for the requested time', () async {
      final sw = Stopwatch()..start();
      await radarSleep(30, RadarAbort());
      expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(20));
    });

    test('throws immediately when already aborted', () async {
      final abort = RadarAbort()..abort();
      await expectLater(radarSleep(5000, abort), throwsA(isA<RadarAborted>()));
    });

    test('a later abort cuts a long sleep short', () async {
      final abort = RadarAbort();
      final sw = Stopwatch()..start();
      final pending = radarSleep(10000, abort);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      abort.abort();
      await expectLater(pending, throwsA(isA<RadarAborted>()));
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });
  });

  group('RadarController history', () {
    test('loads empty history when nothing was saved', () async {
      SharedPreferences.setMockInitialValues({});
      final h = _Harness(
        info: {'online': true, 'netType': 'wifi', 'hasV4': true},
      );
      await h.radar.init();
      expect(h.radar.hasHistory, isFalse);
      expect(h.radar.history, isEmpty);
      expect(h.radar.run, isNull);
      expect(h.radar.running, isFalse);
      expect(h.radar.restoring, isFalse);
      expect(h.radar.stopping, isFalse);
      expect(h.radar.lineDown, isFalse);
      expect(h.radar.tasksDone, 0);
      expect(h.radar.tasksTotal, 0);
    });

    test("shows this network's latest run, else the newest overall", () async {
      final rB = _run('rB', 'wifi|', startedAt: 100, finishedAt: 200, methods: {
        'warp': _method('warp', RadarStatus.works),
      });
      final rA = _run('rA', 'cell|MCI', startedAt: 300, finishedAt: 400, methods: {
        'warp': _method('warp', RadarStatus.works),
      });
      final saved = jsonEncode({
        'v': 1,
        'runs': [rB.toJson(), rA.toJson()],
      });

      SharedPreferences.setMockInitialValues({_prefsKey: saved});
      final cell = _Harness(
        info: {'online': true, 'netType': 'cell', 'operator': 'MCI'},
      );
      await cell.radar.init();
      expect(cell.radar.run?.id, 'rA');
      expect(cell.radar.history.map((r) => r.id).toList(), ['rA', 'rB']);

      SharedPreferences.setMockInitialValues({_prefsKey: saved});
      final wifi = _Harness(info: {'online': true, 'netType': 'wifi'});
      await wifi.radar.init();
      expect(wifi.radar.run?.id, 'rB');

      SharedPreferences.setMockInitialValues({_prefsKey: saved});
      final other = _Harness(info: {'online': true, 'netType': 'ethernet'});
      await other.radar.init();
      expect(other.radar.run?.id, 'rA');
    });

    test('closes a run left unfinished and saves it back as interrupted',
        () async {
      final unfinished = RadarRun(
        id: 'u1',
        netKey: 'cell|MCI',
        netLabel: 'MCI',
        startedAt: 500,
        methods: {
          'warp': _method(
            'warp',
            RadarStatus.checking,
            pending: 1,
            step: RadarStep.measuring,
            stepNote: 'سنجش…',
            variants: [_variant('w', RadarStatus.checking)],
          ),
          'psiphon': _method('psiphon', RadarStatus.waiting),
          'tor': _method(
            'tor',
            RadarStatus.works,
            variants: [_variant('t', RadarStatus.works)],
          ),
          'singbox': _method('singbox', RadarStatus.failed, reason: 'بسته'),
        },
      );
      SharedPreferences.setMockInitialValues({
        _prefsKey: jsonEncode({
          'v': 1,
          'runs': [unfinished.toJson()],
        }),
      });
      final h = _Harness(
        info: {'online': true, 'netType': 'cell', 'operator': 'MCI'},
      );
      await h.radar.init();
      expect(h.radar.history, hasLength(1));
      final r = h.radar.history.single;
      expect(r.id, 'u1');
      expect(r.finishedAt, isNotNull);
      expect(r.end, RadarEndReason.interrupted);
      expect(r.partial, isTrue);
      expect(r.methods['warp']!.status, RadarStatus.inconclusive);
      expect(r.methods['warp']!.reason, 'تست کامل نشد');
      expect(r.methods['warp']!.step, isNull);
      expect(r.methods['warp']!.variants.single.status, RadarStatus.inconclusive);
      expect(r.methods['warp']!.variants.single.reason, 'تست کامل نشد');
      expect(r.methods['psiphon']!.status, RadarStatus.cancelled);
      expect(r.methods['psiphon']!.reason, 'بررسی نیمه‌کاره ماند');
      expect(r.methods['tor']!.status, RadarStatus.works);
      expect(r.methods['singbox']!.status, RadarStatus.failed);
      expect(r.methods['singbox']!.reason, 'بسته');
      expect(h.radar.run?.id, 'u1');

      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      expect(raw, isNotNull);
      final saved = jsonDecode(raw!) as Map<String, dynamic>;
      final runs = saved['runs'] as List;
      expect(runs, hasLength(1));
      final first = runs.single as Map<String, dynamic>;
      expect(first['id'], 'u1');
      expect(first['end'], 'interrupted');
      expect(first['fi'], isA<num>());
      final savedMethods = first['m'] as List;
      final warp = savedMethods.firstWhere((m) => m['id'] == 'warp');
      expect(warp['s'], 'inconclusive');
      expect(warp['r'], 'تست کامل نشد');

      // A fresh controller reads the fixed run cleanly.
      final again = _Harness(
        info: {'online': true, 'netType': 'cell', 'operator': 'MCI'},
      );
      await again.radar.init();
      expect(again.radar.history.single.end, RadarEndReason.interrupted);
      expect(again.radar.run?.id, 'u1');
    });

    test('keeps only the five newest runs', () async {
      final runs = <RadarRun>[
        for (var i = 1; i <= 6; i++)
          _run(
            'r$i',
            i == 4 ? 'wifi|' : 'net$i|',
            startedAt: i * 100,
            finishedAt: i * 100 + 10,
          ),
        RadarRun(
          id: 'u7',
          netKey: 'other|',
          netLabel: 'other',
          startedAt: 700,
        ),
      ];
      SharedPreferences.setMockInitialValues({
        _prefsKey: jsonEncode({
          'v': 1,
          'runs': runs.map((r) => r.toJson()).toList(),
        }),
      });
      final h = _Harness(info: {'online': true, 'netType': 'wifi'});
      await h.radar.init();
      expect(
        h.radar.history.map((r) => r.id).toList(),
        ['u7', 'r6', 'r5', 'r4', 'r3'],
      );
      expect(h.radar.history.first.end, RadarEndReason.interrupted);
      expect(h.radar.run?.id, 'r4');

      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString(_prefsKey)!) as Map;
      expect(saved['runs'], hasLength(5));
    });

    test('corrupt or malformed saved data never breaks startup', () async {
      for (final raw in [
        '{not json',
        jsonEncode({'runs': 'nope'}),
        jsonEncode({'runs': 5}),
      ]) {
        SharedPreferences.setMockInitialValues({_prefsKey: raw});
        final h = _Harness(info: {'online': true, 'netType': 'wifi'});
        await h.radar.init();
        expect(h.radar.hasHistory, isFalse, reason: raw);
        expect(h.radar.run, isNull, reason: raw);
      }

      SharedPreferences.setMockInitialValues({
        _prefsKey: jsonEncode({
          'runs': [
            'x',
            {'id': ''},
            {'id': 'no-time', 'nl': 'Wi-Fi', 'st': 3},
            {'id': 'ok', 'nk': 'wifi|', 'nl': 'Wi-Fi', 'st': 5, 'fi': 6, 'end': 'done'},
            {
              'id': 'ok2',
              'nl': 'Wi-Fi',
              'st': 10,
              'fi': 20,
              'end': 'done',
              'm': [
                {'id': 'warp', 's': 'works'},
              ],
            },
          ],
        }),
      });
      final h = _Harness(info: {'online': true, 'netType': 'wifi'});
      await h.radar.init();
      // 'no-time' has no finish time, so it is closed as interrupted and kept
      // among the newest five by startedAt.
      expect(
        h.radar.history.map((r) => r.id).toList(),
        ['ok2', 'ok', 'no-time'],
      );
      expect(h.radar.history[2].end, RadarEndReason.interrupted);
      expect(h.radar.history[0].methods['warp']!.status, RadarStatus.works);
    });

    test('accepts a bare JSON list of runs as well', () async {
      final a = _run('a', 'wifi|', startedAt: 10, finishedAt: 20);
      SharedPreferences.setMockInitialValues({
        _prefsKey: jsonEncode([a.toJson()]),
      });
      final h = _Harness(info: {'online': true, 'netType': 'wifi'});
      await h.radar.init();
      expect(h.radar.history.single.id, 'a');
    });

    test('show selects a stored run and notifies listeners', () async {
      final r1 = _run('r1', 'netA', startedAt: 300, finishedAt: 310, methods: {
        'warp': _method('warp', RadarStatus.works),
        'psiphon': _method('psiphon', RadarStatus.failed),
        'tor': _method('tor', RadarStatus.weak),
      });
      final r2 = _run('r2', 'netA', startedAt: 200, finishedAt: 210, methods: {
        'warp': _method('warp', RadarStatus.works),
        'psiphon': _method('psiphon', RadarStatus.failed),
      });
      SharedPreferences.setMockInitialValues({
        _prefsKey: jsonEncode({
          'v': 1,
          'runs': [r1.toJson(), r2.toJson()],
        }),
      });
      final h = _Harness(
        info: {'online': true, 'netType': 'cell', 'operator': 'MCI'},
      );
      await h.radar.init();
      expect(h.radar.run?.id, 'r1');

      var notifications = 0;
      void listener() => notifications++;
      h.radar.addListener(listener);
      addTearDown(() => h.radar.removeListener(listener));

      final shown = _run('shown', 'other|', startedAt: 50, finishedAt: 60);
      h.radar.show(shown);
      expect(h.radar.run?.id, 'shown');
      expect(notifications, 1);

      expect(h.radar.historyFor('netA')['warp'], (ok: 2, runs: 2));
      expect(h.radar.historyFor('netA')['psiphon'], (ok: 0, runs: 2));
      expect(h.radar.historyFor('netA')['tor'], (ok: 0, runs: 1));
      expect(
        h.radar.historyFor('netA', excludeRunId: 'r1')['warp'],
        (ok: 1, runs: 1),
      );
      expect(h.radar.historyFor('netA', excludeRunId: 'r1').containsKey('tor'),
          isFalse);
    });
  });

  group('RadarController check', () {
    test('reports offline, foreign VPN, ready and own VPN states', () async {
      final offline = _Harness(info: {'online': false});
      final off = await offline.radar.check();
      expect(off.kind, RadarCheckKind.offline);
      expect(off.label, isNull);

      final offlineForeign = _Harness(
        info: {'online': false, 'vpnActive': true},
      );
      // An active foreign VPN is reported before the line's online flag.
      expect(
        (await offlineForeign.radar.check()).kind,
        RadarCheckKind.foreignVpn,
      );

      final foreign = _Harness(
        info: {'online': true, 'netType': 'wifi', 'vpnActive': true},
      );
      final f = await foreign.radar.check();
      expect(f.kind, RadarCheckKind.foreignVpn);

      final ready = _Harness(info: {'online': true, 'netType': 'wifi'});
      final ok = await ready.radar.check();
      expect(ok.kind, RadarCheckKind.ok);

      final failing = _Harness(
        reader: () async => throw StateError('bridge unavailable'),
      );
      expect((await failing.radar.check()).kind, RadarCheckKind.offline);
    });

    test('our own VPN is named and blocks start without pause approval',
        () async {
      final h = _Harness(info: {'online': true, 'netType': 'wifi'});
      h.openvpn.stage = VPNStage.connecting;
      final chk = await h.radar.check();
      expect(chk.kind, RadarCheckKind.ourVpn);
      expect(chk.label, 'OpenVPN');

      expect(h.radar.start(), isFalse);
      expect(h.radar.running, isFalse);
      expect(await h.radar.retest('warp'), isFalse);
      expect(h.radar.running, isFalse);
      await h.radar.waitIdle();
      expect(h.radar.running, isFalse);

      h.openvpn.stage = VPNStage.disconnected;
      expect((await h.radar.check()).kind, RadarCheckKind.ok);
    });
  });
}
