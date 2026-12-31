import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sing_box/sing_box.dart';

import '../app_state.dart';
import '../services/embedded_cores_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/screen_header.dart';

/// Quick Connect: real automatic selection. It never invents a server:
/// 1) if saved profiles exist, measures every one with a real proxy HTTP
///    request and connects to the fastest working profile;
/// 2) if none exist or none works, runs FLUX's real fetch-and-test sync once
///    and measures the resulting configs;
/// 3) if still nothing works, tries the bundled free engines in priority order
///    (only engines actually available on this device).
class QuickConnectScreen extends StatefulWidget {
  const QuickConnectScreen({super.key, required this.app});

  final AppState app;

  @override
  State<QuickConnectScreen> createState() => _QuickConnectScreenState();
}

class _QuickConnectScreenState extends State<QuickConnectScreen> {
  final _singBox = SingBox.instance;
  final _stateStream = SingBox.instance.watchConnectionState();

  bool _running = false;
  final List<String> _logs = [];
  String? _result;
  bool _resultOk = false;
  int _pingDone = 0;
  int _pingTotal = 0;
  String _stage = '';

  AppState get _app => widget.app;

  @override
  void initState() {
    super.initState();
    _app.addListener(_onAppChanged);
  }

  @override
  void dispose() {
    _app.removeListener(_onAppChanged);
    super.dispose();
  }

  void _onAppChanged() {
    if (mounted) setState(() {});
  }

  void _log(String line) {
    if (!mounted) return;
    setState(() {
      _logs.add(line);
      if (_logs.length > 80) _logs.removeAt(0);
    });
  }

  Future<void> _disconnectAll() async {
    final embedded = _app.embedded;
    final openvpn = _app.openvpn;
    if (embedded.isActive) {
      try {
        await embedded.disconnect();
      } catch (_) {}
    }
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
    _app.freeConfigs.cancelForConnection();
  }

  Future<void> _runQuickConnect() async {
    if (_running) return;
    final embedded = _app.embedded;
    final openvpn = _app.openvpn;
    if (_singBox.status.isActive || embedded.isActive || openvpn.isActive) {
      setState(() {
        _running = true;
        _result = null;
        _stage = 'در حال قطع اتصال فعلی…';
      });
      try {
        await _disconnectAll();
        if (mounted) {
          setState(() {
            _running = false;
            _result = 'اتصال فعلی قطع شد.';
            _resultOk = true;
            _stage = '';
          });
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _running = false;
            _result = 'قطع اتصال ممکن نشد: ${friendlyError(e.toString())}';
            _resultOk = false;
            _stage = '';
          });
        }
      }
      return;
    }

    setState(() {
      _running = true;
      _logs.clear();
      _result = null;
      _resultOk = false;
      _pingDone = 0;
      _pingTotal = 0;
      _stage = 'آماده‌سازی…';
    });

    try {
      _app.freeConfigs.cancelForConnection();
      if (!embedded.loaded) {
        try {
          await embedded.init();
        } catch (_) {}
      }
      var servers = await _singBox.getServerConfigs();

      if (servers.isEmpty) {
        _stage = 'دریافت و تست کانفیگ‌های رایگان (FLUX)…';
        _log('هیچ کانفیگی ذخیره نشده؛ اجرای همگام‌سازی واقعی FLUX…');
        final outcome = await _app.freeConfigs.syncNow();
        _log(outcome.message);
        servers = await _singBox.getServerConfigs();
      }

      if (servers.isNotEmpty) {
        _stage = 'اندازه‌گیری تأخیر واقعی ${servers.length} کانفیگ…';
        _log('اندازه‌گیری تأخیر واقعی ${servers.length} کانفیگ از طریق پروکسی (HTTP HEAD)…');
        setState(() {
          _pingDone = 0;
          _pingTotal = servers.length;
        });
        final byId = <String, SingBoxPingResult>{};
        final done = Completer<void>();
        late StreamSubscription<SingBoxPingResult> sub;
        sub = _singBox
            .pingServers(
              servers,
              method: SingBoxPingMethod.proxyHead,
              concurrency: 6,
              timeout: const Duration(seconds: 6),
            )
            .listen(
              (r) {
                if (r.serverId != null) byId[r.serverId!] = r;
                if (mounted) {
                  setState(() => _pingDone = byId.length);
                }
              },
              onDone: () {
                if (!done.isCompleted) done.complete();
              },
              onError: (Object e) {
                _log('خطا در اندازه‌گیری: ${friendlyError(e.toString())}');
                if (!done.isCompleted) done.complete();
              },
              cancelOnError: false,
            );
        await done.future.timeout(
          Duration(seconds: 12 + servers.length * 8),
          onTimeout: () {
            unawaited(sub.cancel());
          },
        );
        await sub.cancel();

        final working = servers
            .where((s) => byId[s.id]?.success == true)
            .toList(growable: false)
          ..sort(
            (a, b) => byId[a.id]!.ping.compareTo(byId[b.id]!.ping),
          );
        final successCount = working.length;
        _log(
          'نتیجهٔ اندازه‌گیری: $successCount کانفیگ سالم از ${servers.length} کانفیگ.',
        );
        if (working.isNotEmpty) {
          final best = working.first;
          final ping = byId[best.id]!.ping;
          _log('سریع‌ترین کانفیگ سالم: «${best.name}» (${best.protocol.toUpperCase()} — ${ping}ms)');
          _stage = 'اتصال به «${best.name}»…';
          if (mounted) setState(() {});
          await _singBox.setActiveServerConfig(best.id);
          await _singBox.requestNotificationPermission();
          await _singBox.connectToServer(best);
          _app.serversChanged();
          final connected = _singBox.status == SingBoxConnectionStatus.connected ||
              _singBox.status.isActive;
          if (mounted) {
            setState(() {
              _running = false;
              _resultOk = connected;
              _result = connected
                  ? 'اتصال سریع به «${best.name}» برقرار شد (${ping}ms).'
                  : 'اتصال به «${best.name}» آغاز شد ولی هنوز متصل نشده است؛ وضعیت را در صفحهٔ اصلی ببین.';
              _stage = '';
            });
          }
          return;
        }
        _log('هیچ‌کدام از کانفیگ‌های ذخیره‌شده در تست واقعی پاسخ ندادند.');
      } else {
        _log('از منابع رایگان هم کانفیگ قابل‌استفاده‌ای به دست نیامد.');
      }

      // Fallback: bundled free engines, only those genuinely available here.
      const order = [
        EmbeddedCoreKind.warp,
        EmbeddedCoreKind.psiphon,
        EmbeddedCoreKind.lantern,
        EmbeddedCoreKind.urnetwork,
        EmbeddedCoreKind.geph,
        EmbeddedCoreKind.tor,
      ];
      EmbeddedCoreKind? pick;
      for (final kind in order) {
        if (embedded.isAvailable(kind)) {
          pick = kind;
          break;
        }
      }
      if (pick == null) {
        if (mounted) {
          setState(() {
            _running = false;
            _resultOk = false;
            _result =
                'هیچ کانفیگ سالمی پیدا نشد و هیچ هستهٔ داخلی رایگانی روی این دستگاه در دسترس نیست. یک کانفیگ دستی اضافه کن یا در صفحهٔ موتورها علت ناموجود بودن را ببین.';
            _stage = '';
          });
        }
        return;
      }

      _stage = 'اتصال به هستهٔ داخلی ${pick.title}…';
      _log('رفتن به گزینهٔ جایگزین: اتصال به ${pick.title} (رایگان و داخلی)…');
      if (mounted) setState(() {});
      await embedded.connect(pick);
      final connected = embedded.isKindConnected(pick);
      if (mounted) {
        setState(() {
          _running = false;
          _resultOk = connected;
          _result = connected
              ? 'اتصال سریع با ${pick!.title} برقرار شد.'
              : 'اتصال به ${pick!.title} ناموفق بود: ${embedded.error ?? 'دلیل نامشخص — گزارش‌ها را ببین.'}';
          _stage = '';
        });
      }
      if (connected) _log('اتصال داخلی ${pick.title} برقرار شد.');
      _app.serversChanged();
    } catch (e) {
      if (mounted) {
        setState(() {
          _running = false;
          _resultOk = false;
          _result = 'اتصال سریع ناموفق بود: ${friendlyError(e.toString())}';
          _stage = '';
        });
      }
    } finally {
      if (mounted && _running) {
        setState(() {
          _running = false;
          _stage = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: PageBackground(
        child: SafeArea(
          child: StreamBuilder<SingBoxConnectionState>(
            stream: _stateStream,
            initialData: _singBox.state,
            builder: (context, snapshot) {
              final status =
                  snapshot.data?.status ?? SingBoxConnectionStatus.disconnected;
              final embedded = _app.embedded;
              final anyActive =
                  status.isActive || embedded.isActive || _app.openvpn.isActive;
              final String statusTitle;
              final String statusSubtitle;
              final Color statusColor;
              if (embedded.isConnecting) {
                statusTitle = 'در حال اتصال هستهٔ داخلی…';
                statusSubtitle =
                    embedded.progressText ?? (embedded.kind?.title ?? '');
                statusColor = AppColors.warning;
              } else if (status == SingBoxConnectionStatus.connected) {
                statusTitle = 'متصل با sing-box';
                statusSubtitle = 'برای قطع اتصال بزن';
                statusColor = AppColors.success;
              } else if (embedded.isConnected) {
                statusTitle =
                    'متصل با ${embedded.connectedKind?.title ?? 'هستهٔ داخلی'}';
                statusSubtitle = 'برای قطع اتصال بزن';
                statusColor = AppColors.success;
              } else if (status.isActive || embedded.isActive) {
                statusTitle = 'در حال اتصال یا قطع…';
                statusSubtitle = 'چند لحظه صبر کن';
                statusColor = AppColors.warning;
              } else if (_app.openvpn.isActive) {
                statusTitle = 'OpenVPN فعال است';
                statusSubtitle = 'برای قطع اتصال بزن';
                statusColor = AppColors.success;
              } else {
                statusTitle = 'آماده';
                statusSubtitle =
                    'با یک ضربه سریع‌ترین مسیر واقعی انتخاب و وصل می‌شود';
                statusColor = AppColors.muted;
              }

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                children: [
                  const SubScreenHeader(
                    title: 'اتصال سریع',
                    subtitle: 'اندازه‌گیری واقعی و انتخاب خودکار سریع‌ترین مسیر',
                  ),
                  AppCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(
                                anyActive
                                    ? Icons.shield_rounded
                                    : Icons.bolt_rounded,
                                color: statusColor,
                              ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    statusTitle,
                                    style: const TextStyle(
                                      fontFamily: 'Vazirmatn',
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    statusSubtitle,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                            StatusPill(
                              label: anyActive ? 'فعال' : 'آماده',
                              color: statusColor,
                            ),
                          ],
                        ),
                        if (_running) ...[
                          const SizedBox(height: 16),
                          if (_pingTotal > 0) ...[
                            LinearProgressIndicator(
                              value: _pingDone / _pingTotal,
                              minHeight: 6,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'تست $_pingDone از $_pingTotal کانفیگ',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 6),
                          ] else ...[
                            const LinearProgressIndicator(minHeight: 6),
                            const SizedBox(height: 8),
                          ],
                          Text(
                            _stage.isEmpty ? 'در حال اجرا…' : _stage,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _running ? null : _runQuickConnect,
                            icon: _running
                                ? const SizedBox(
                                    width: 17,
                                    height: 17,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                    ),
                                  )
                                : Icon(
                                    anyActive
                                        ? Icons.power_settings_new_rounded
                                        : Icons.bolt_rounded,
                                  ),
                            label: Text(
                              _running
                                  ? 'در حال اجرا…'
                                  : anyActive
                                      ? 'قطع اتصال'
                                      : 'اتصال سریع',
                            ),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_result != null) ...[
                    const SizedBox(height: 12),
                    AppCard(
                      padding: const EdgeInsets.all(13),
                      borderColor: (_resultOk
                              ? AppColors.success
                              : AppColors.warning)
                          .withValues(alpha: 0.4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            _resultOk
                                ? Icons.check_circle_rounded
                                : Icons.info_outline_rounded,
                            color: _resultOk
                                ? AppColors.success
                                : AppColors.warning,
                            size: 20,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              _result!,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(height: 1.7),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              color: AppColors.primary,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'اتصال سریع چطور کار می‌کند؟',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '۱) اگر کانفیگی ذخیره داری، همه را با یک درخواست HTTP واقعی از داخل پروکسی تست می‌کند و سریع‌ترین پاسخ واقعی را انتخاب و وصل می‌کند.\n۲) اگر کانفیگی نداری یا هیچ‌کدام جواب ندهد، یک بار FLUX منابع عمومی را دریافت و تست واقعی می‌کند.\n۳) اگر باز هم مسیری جواب ندهد، هسته‌های داخلی رایگان (WARP، سایفون توربو، Lantern، URnetwork، Geph، Tor) را به‌ترتیب در دسترس بودن امتحان می‌کند.\n\nهیچ عدد یا اتصال ساختگی نمایش داده نمی‌شود؛ اگر شبکه‌ات اجازه ندهد، نتیجه صادقانه ناموفق است. الهام‌گرفته از Quick Connect در MLM VPN — Original developer: mlmvpn — https://github.com/mlmvpn',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                height: 1.8,
                              ),
                        ),
                      ],
                    ),
                  ),
                  if (_logs.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    const SectionTitle(
                      'گزارش زندهٔ اتصال سریع',
                      subtitle: 'هر خط نتیجهٔ یک مرحلهٔ واقعی است',
                    ),
                    AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final line in _logs)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Padding(
                                    padding: EdgeInsets.only(top: 5),
                                    child: Icon(
                                      Icons.circle,
                                      size: 5,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      line,
                                      style: const TextStyle(
                                        fontFamily: 'Vazirmatn',
                                        fontSize: 11.5,
                                        height: 1.6,
                                        color: AppColors.mutedStrong,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
