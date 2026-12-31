import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:takvpn/app_state.dart';
import 'package:takvpn/screens/radar_screen.dart';
import 'package:takvpn/services/radar/radar_models.dart';
import 'package:takvpn/theme.dart';

RadarVariantResult _variant(
  String label,
  RadarStatus status, {
  RadarNumbers numbers = const RadarNumbers(),
  String? reason,
}) =>
    RadarVariantResult(
      id: label.toLowerCase(),
      label: label,
      status: status,
      numbers: numbers,
      reason: reason,
      full: true,
      at: 90000,
    );

const _line = LineFacts(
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
  v4Ms: 85,
  tcpOk: 5,
  tcpTotal: 8,
  tcpMs: 130,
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
  clockSkewS: 2,
  mbps: 7.5,
);

RadarRun _finishedRun() => RadarRun(
      id: 'run-1',
      netKey: 'cell|MCI',
      netLabel: 'MCI',
      startedAt: 0,
      finishedAt: 90000,
      end: RadarEndReason.done,
      line: _line,
      methods: {
        'warp': RadarMethodResult(
          id: 'warp',
          status: RadarStatus.works,
          updatedAt: 90000,
          variants: [
            _variant(
              'WARP',
              RadarStatus.works,
              numbers: const RadarNumbers(
                connectMs: 1100,
                latencyMs: 180,
                latencyP95Ms: 240,
                stabilityOk: 6,
                stabilityTotal: 6,
                mbps: 8.2,
                filtered: RadarTri.yes,
                exitCountry: 'DE',
              ),
            ),
          ],
        ),
        'psiphon': RadarMethodResult(
          id: 'psiphon',
          status: RadarStatus.weak,
          reason: 'سرعت خیلی کم است',
          updatedAt: 90000,
          variants: [
            _variant(
              'Psiphon',
              RadarStatus.weak,
              reason: 'سرعت خیلی کم است',
              numbers: const RadarNumbers(
                latencyMs: 720,
                stabilityOk: 4,
                stabilityTotal: 6,
                mbps: 0.4,
                filtered: RadarTri.yes,
                exitCountry: 'NL',
              ),
            ),
          ],
        ),
        'singbox': RadarMethodResult(
          id: 'singbox',
          status: RadarStatus.works,
          updatedAt: 90000,
          variants: [
            _variant(
              'Sing-box',
              RadarStatus.works,
              numbers: const RadarNumbers(
                connectMs: 1800,
                latencyMs: 260,
                latencyP95Ms: 340,
                stabilityOk: 6,
                stabilityTotal: 6,
                mbps: 2.0,
                filtered: RadarTri.yes,
                exitCountry: 'NL',
              ),
            ),
          ],
        ),
        'openvpn': const RadarMethodResult(
          id: 'openvpn',
          status: RadarStatus.failed,
          reason: 'وصل نشد',
        ),
      },
    );

RadarRun _partialRun() => RadarRun(
      id: 'run-2',
      netKey: 'cell|MCI',
      netLabel: 'MCI',
      startedAt: 0,
      finishedAt: 40000,
      end: RadarEndReason.lineDown,
      line: _line,
      pausedLabel: 'WARP',
      restored: false,
      methods: {
        'warp': RadarMethodResult(
          id: 'warp',
          status: RadarStatus.works,
          variants: [
            _variant(
              'WARP',
              RadarStatus.works,
              numbers: const RadarNumbers(
                latencyMs: 190,
                stabilityOk: 6,
                stabilityTotal: 6,
                mbps: 6.5,
                filtered: RadarTri.yes,
                exitCountry: 'DE',
              ),
            ),
          ],
        ),
        'psiphon': const RadarMethodResult(
          id: 'psiphon',
          status: RadarStatus.cancelled,
          reason: 'اینترنت قطع شد',
        ),
      },
    );

Widget _host(AppState app) => MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
      home: RadarScreen(app: app),
    );

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  testWidgets('renders a finished run with the best pick and line facts',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(480, 3600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState();
    app.radar.show(_finishedRun());
    await tester.pumpWidget(_host(app));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('رادار اینترنت'), findsOneWidget);
    expect(find.text('کدام روش روی اینترنت شما کار می‌کند؟'), findsOneWidget);
    expect(find.text('بررسی دوباره'), findsOneWidget);
    expect(find.text('بهترین انتخاب برای اینترنت شما'), findsOneWidget);
    expect(find.text('اینترنت شما'), findsOneWidget);
    expect(find.text('WARP'), findsWidgets);
    expect(find.text('سایفون توربو'), findsWidgets);
    expect(find.text('کار می‌کند'), findsWidgets);
    expect(find.text('ضعیف'), findsWidgets);
    expect(find.text('کامل'), findsWidgets);
    expect(find.text('ادامهٔ بررسی'), findsNothing);
    expect(tester.takeException(), isNull);

    await _unmount(tester);
  });

  testWidgets('a partial run offers to continue and says the VPN is down',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(480, 3600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState();
    app.radar.show(_partialRun());
    await tester.pumpWidget(_host(app));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('رادار اینترنت'), findsOneWidget);
    expect(find.textContaining('بررسی کامل نشد'), findsOneWidget);
    expect(find.text('ادامهٔ بررسی'), findsOneWidget);
    expect(find.textContaining('بعد از بررسی خودکار وصل نشد'), findsOneWidget);
    expect(
      find.text('اتصال «WARP» بعد از بررسی خودکار وصل نشد؛ از صفحهٔ اصلی دوباره وصل شو.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await _unmount(tester);
  });

  testWidgets('shows the intro and start button before any run',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(480, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final app = AppState();
    await tester.pumpWidget(_host(app));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('رادار اینترنت'), findsOneWidget);
    expect(find.text('شروع بررسی'), findsOneWidget);
    expect(find.text('اینترنت شما چه شکلی است؟'), findsOneWidget);
    expect(find.text('ادامهٔ بررسی'), findsNothing);
    expect(find.text('بهترین انتخاب برای اینترنت شما'), findsNothing);
    expect(tester.takeException(), isNull);

    await _unmount(tester);
  });
}
