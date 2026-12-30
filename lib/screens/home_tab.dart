import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sing_box/sing_box.dart';

import '../app_info.dart';
import '../app_state.dart';
import '../services/embedded_cores_service.dart';
import '../services/native_bridge.dart';
import '../services/radar/radar_controller.dart';
import '../services/radar/radar_models.dart';
import '../services/radar/radar_score.dart';
import '../services/update_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'radar_screen.dart';

class HomeTab extends StatefulWidget {
  const HomeTab({super.key, required this.app});

  final AppState app;

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> with WidgetsBindingObserver {
  final _singBox = SingBox.instance;

  SingBoxServerConfig? _active;
  int _serverCount = 0;
  bool _busy = false;
  String? _toggleError;
  SingBoxPingResult? _ping;
  bool _pinging = false;
  Timer? _ticker;
  StreamSubscription<SingBoxConnectionStatus>? _statusSub;
  late final Stream<SingBoxConnectionState> _stateStream;
  late final Listenable _listenable;
  final PageController _gridController = PageController();
  int _gridPage = 0;
  int _loadSeq = 0;
  int _lastRevision = -1;
  int _lastTab = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.app.addListener(_onAppChanged);
    _listenable = Listenable.merge([widget.app, widget.app.embedded]);
    // Create the stream once: watchConnectionState() returns a fresh stream on
    // every call, and calling it from build() would resubscribe on each rebuild.
    _stateStream = _singBox.watchConnectionState();
    _statusSub = _singBox.watchConnectionStatus().listen((_) => _loadActive());
    _loadActive();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _singBox.isConnected) setState(() {});
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.app.removeListener(_onAppChanged);
    _statusSub?.cancel();
    _ticker?.cancel();
    _gridController.dispose();
    super.dispose();
  }

  void _onAppChanged() {
    final revision = widget.app.serversRevision;
    final tab = widget.app.tab;
    if (revision != _lastRevision || (tab == 0 && _lastTab != 0)) {
      _lastRevision = revision;
      _loadActive();
    }
    _lastTab = tab;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _singBox
          .updateSubscriptions(onlyStale: true)
          .catchError((_) => <SingBoxSubscription>[]);
      widget.app.freeConfigs.syncIfDue();
      widget.app.updates.onAppResumed();
      widget.app.updates.checkForUpdate();
      _loadActive();
    }
  }

  Future<void> _loadActive() async {
    final seq = ++_loadSeq;
    try {
      final active = await _singBox.getActiveServerConfig();
      final servers = await _singBox.getServerConfigs();
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _active = active;
        _serverCount = servers.length;
      });
    } catch (_) {}
  }

  Future<void> _toggle(SingBoxConnectionStatus status) async {
    if (_busy) return;
    final embedded = widget.app.embedded;
    // While an embedded core is starting/stopping, the hero button cancels.
    if (embedded.isActive && !embedded.isConnected) {
      await embedded.disconnect();
      return;
    }
    setState(() {
      _busy = true;
      _toggleError = null;
      _ping = null;
    });
    try {
      if (status.isActive) {
        if (embedded.isActive) {
          await embedded.disconnect();
        } else {
          await _singBox.disconnect();
        }
      } else {
        final active = await _singBox.getActiveServerConfig();
        if (active == null) {
          if (mounted) {
            showAppSnack(context, 'اول یک سرور یا کانفیگ اضافه کن.');
            widget.app.goTab(1);
          }
          return;
        }
        if (embedded.isActive) {
          await embedded.stopForOtherMode();
        }
        if (widget.app.openvpn.isActive) {
          await widget.app.openvpn.disconnect();
        }
        // Stop a running free-config probe before starting the tunnel.
        widget.app.freeConfigs.cancelForConnection();
        await _singBox.requestNotificationPermission();
        await _singBox.connectToServer(active);
      }
    } on SingBoxPermissionException {
      _toggleError = 'دسترسی VPN داده نشد. برای اتصال باید اجازه بدهی.';
    } on SingBoxException catch (e) {
      _toggleError = friendlyError(e.message);
    } catch (e) {
      _toggleError = friendlyError(e.toString());
    } finally {
      await _loadActive();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _measurePing() async {
    if (_pinging) return;
    setState(() {
      _pinging = true;
      _ping = null;
    });
    try {
      final result = await _singBox.pingCurrentServer(
        method: SingBoxPingMethod.proxyHead,
      );
      if (mounted) setState(() => _ping = result);
    } catch (e) {
      if (mounted) {
        setState(() {
          _ping = SingBoxPingResult.failure(e.toString());
        });
      }
    } finally {
      if (mounted) setState(() => _pinging = false);
    }
  }

  Future<void> _syncFree() async {
    final fc = widget.app.freeConfigs;
    if (fc.syncing) {
      if (mounted) {
        showAppSnack(context, 'دریافت و تست کانفیگ‌های رایگان همین حالا در حال انجام است.');
      }
      return;
    }
    if (!mounted) return;
    showAppSnack(
      context,
      'دریافت کانفیگ‌های رایگان شروع شد؛ تست واقعی ممکن است کمی طول بکشد.',
    );
    final outcome = await fc.syncNow();
    if (!mounted || outcome.cancelled) return;
    showAppSnack(context, outcome.message, error: !outcome.success);
  }

  Future<void> _cycleServer() async {
    try {
      final servers = await _singBox.getServerConfigs();
      if (!mounted) return;
      if (servers.isEmpty) {
        showAppSnack(context, 'اول یک سرور یا کانفیگ اضافه کن.');
        widget.app.goTab(1);
        return;
      }
      final active = await _singBox.getActiveServerConfig();
      final index = active == null
          ? -1
          : servers.indexWhere((server) => server.id == active.id);
      final next = servers[(index + 1) % servers.length];
      await _singBox.setActiveServerConfig(next.id);
      widget.app.serversChanged();
      await _loadActive();
      if (mounted) showAppSnack(context, 'سرور فعال: ${next.name}');
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'تغییر سرور ممکن نشد: $e', error: true);
      }
    }
  }

  Future<void> _quickPing() async {
    if (!_singBox.isConnected) {
      if (mounted) {
        showAppSnack(
          context,
          'برای تست پینگ، اول یک اتصال فعال داشته باش.',
          error: true,
        );
      }
      return;
    }
    await _measurePing();
  }

  Future<void> _disconnectAll() async {
    final embedded = widget.app.embedded;
    final openvpn = widget.app.openvpn;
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
    widget.app.freeConfigs.cancelForConnection();
    if (mounted) showAppSnack(context, 'همهٔ اتصال‌ها قطع شد.');
  }

  Future<void> _checkUpdates() async {
    final updates = widget.app.updates;
    if (updates.isChecking) {
      if (mounted) showAppSnack(context, 'بررسی به‌روزرسانی همین حالا در حال انجام است.');
      return;
    }
    showAppSnack(context, 'در حال بررسی به‌روزرسانی…');
    await updates.checkForUpdate(manual: true);
    if (!mounted) return;
    final text = updates.error ?? updates.message;
    if (text != null && text.isNotEmpty) {
      showAppSnack(context, text, error: updates.error != null);
    }
  }

  Future<void> _toggleAutoSync() async {
    final fc = widget.app.freeConfigs;
    final next = !fc.autoEnabled;
    await fc.setAutoEnabled(next);
    if (mounted) {
      showAppSnack(
        context,
        next
            ? 'بروزرسانی خودکار کانفیگ‌های رایگان روشن شد.'
            : 'بروزرسانی خودکار کانفیگ‌های رایگان خاموش شد.',
      );
    }
  }

  Future<void> _openLink(String url) async {
    final ok = await NativeBridge.openUrl(url);
    if (!ok && mounted) {
      showAppSnack(context, 'باز کردن لینک ممکن نشد: $url', error: true);
    }
  }

  Future<void> _openRadar() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RadarScreen(app: widget.app),
      ),
    );
    // The radar entry's subtitle/badge reflect the latest run; refresh once
    // the screen is closed (the progress card inside updates live anyway).
    if (mounted) setState(() {});
  }

  void _showContactDialog() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('پشتیبانی SV VPN'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'برای گزارش مشکل، پیشنهاد یا ارتباط مستقیم با توسعه‌دهنده:',
                  style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                        height: 1.7,
                      ),
                ),
                const SizedBox(height: 10),
                _ContactTile(
                  icon: Icons.alternate_email_rounded,
                  color: AppColors.primary,
                  label: 'ایمیل',
                  value: 'farojen212@gmail.com',
                  onTap: () {
                    Navigator.of(dialogContext).pop();
                    _openLink('mailto:farojen212@gmail.com');
                  },
                ),
                _ContactTile(
                  icon: Icons.send_rounded,
                  color: const Color(0xFF38BDF8),
                  label: 'تلگرام',
                  value: '@Sinasrcv',
                  onTap: () {
                    Navigator.of(dialogContext).pop();
                    _openLink('https://t.me/Sinasrcv');
                  },
                ),
                _ContactTile(
                  icon: Icons.code_rounded,
                  color: AppColors.accent,
                  label: 'گیت‌هاب و انتشار نسخه‌ها',
                  value: kGithubRepoUrl,
                  onTap: () {
                    Navigator.of(dialogContext).pop();
                    _openLink(kGithubRepoUrl);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('بستن'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openQuickSearch(List<_QuickActionData> actions) async {
    var query = '';
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final q = query.toLowerCase();
          final filtered = actions
              .where(
                (a) =>
                    q.isEmpty ||
                    a.label.toLowerCase().contains(q) ||
                    a.subtitle.toLowerCase().contains(q),
              )
              .toList(growable: false);
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.72,
              ),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xF21B2B4A), Color(0xF20A1122)],
                ),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(28),
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.16),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 30,
                    offset: const Offset(0, -8),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.borderStrong,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                    child: TextField(
                      autofocus: true,
                      onChanged: (value) {
                        setSheetState(() => query = value.trim());
                      },
                      decoration: const InputDecoration(
                        hintText: 'جست‌وجو در سرویس‌ها و ابزارها…',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  Flexible(
                    child: filtered.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.all(28),
                            child: Text(
                              'موردی پیدا نشد.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          )
                        : ListView.separated(
                            shrinkWrap: true,
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 4),
                            itemBuilder: (context, index) {
                              final action = filtered[index];
                              return ListTile(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                leading: Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(13),
                                    gradient: LinearGradient(
                                      begin: Alignment.topRight,
                                      end: Alignment.bottomLeft,
                                      colors: action.colors,
                                    ),
                                  ),
                                  child: Icon(
                                    action.icon,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                                title: Text(
                                  action.label,
                                  style: const TextStyle(
                                    fontFamily: 'Vazirmatn',
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  action.subtitle,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                trailing: const Icon(
                                  Icons.arrow_back_rounded,
                                  size: 18,
                                  color: AppColors.muted,
                                ),
                                onTap: () {
                                  Navigator.of(sheetContext).pop();
                                  action.onTap();
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<_QuickActionData> _quickActions(SingBoxConnectionStatus status) {
    final embedded = widget.app.embedded;
    final openvpn = widget.app.openvpn;
    final fc = widget.app.freeConfigs;
    final updates = widget.app.updates;
    final radar = widget.app.radar;
    final actions = <_QuickActionData>[];

    // The Internet Radar sits first: it is the quickest way to find out which
    // method actually works on this line.
    actions.add(
      _QuickActionData(
        label: 'رادار اینترنت',
        subtitle: radar.running
            ? 'در حال بررسی'
            : radar.run?.finishedAt != null
                ? 'نتایج بررسی'
                : 'کدام روش کار می‌کند؟',
        icon: Icons.radar_rounded,
        colors: const [Color(0xFF4F46E5), Color(0xFF22D3EE)],
        badgeColor: radar.running ? AppColors.warning : null,
        onTap: _openRadar,
      ),
    );

    for (final kind in EmbeddedCoreKind.values) {
      final colors = switch (kind) {
        EmbeddedCoreKind.warp => const [Color(0xFFF6821F), Color(0xFFFB923C)],
        EmbeddedCoreKind.psiphon => const [Color(0xFF2563EB), Color(0xFF38BDF8)],
        EmbeddedCoreKind.tor => const [Color(0xFF7C3AED), Color(0xFFA78BFA)],
        EmbeddedCoreKind.geph => const [Color(0xFF0D9488), Color(0xFF2DD4BF)],
        EmbeddedCoreKind.urnetwork => const [Color(0xFF4338CA), Color(0xFF818CF8)],
        EmbeddedCoreKind.lantern => const [Color(0xFFEA580C), Color(0xFFFB923C)],
      };
      final icon = switch (kind) {
        EmbeddedCoreKind.warp => Icons.cloud_rounded,
        EmbeddedCoreKind.psiphon => Icons.vpn_lock_rounded,
        EmbeddedCoreKind.tor => Icons.privacy_tip_rounded,
        EmbeddedCoreKind.geph => Icons.blur_on_rounded,
        EmbeddedCoreKind.urnetwork => Icons.hub_rounded,
        EmbeddedCoreKind.lantern => Icons.wb_twilight_rounded,
      };
      String subtitle;
      Color? badge;
      if (embedded.isKindConnected(kind)) {
        subtitle = 'متصل';
        badge = AppColors.success;
      } else if (embedded.isKindStarting(kind)) {
        subtitle = 'در حال اتصال';
        badge = AppColors.warning;
      } else if (embedded.isKindStopping(kind)) {
        subtitle = 'در حال قطع';
        badge = AppColors.warning;
      } else if (embedded.loaded && !embedded.isAvailable(kind)) {
        subtitle = 'ناموجود';
      } else {
        subtitle = 'رایگان';
      }
      actions.add(
        _QuickActionData(
          label: kind.shortName,
          subtitle: subtitle,
          icon: icon,
          colors: colors,
          badgeColor: badge,
          onTap: () => embedded.toggle(kind),
        ),
      );
    }

    actions.addAll([
      _QuickActionData(
        label: 'سرورها',
        subtitle: _serverCount == 0 ? 'خالی' : '$_serverCount سرور',
        icon: Icons.dns_rounded,
        colors: const [Color(0xFF0EA5E9), Color(0xFF22D3EE)],
        onTap: () => widget.app.goTab(1),
      ),
      _QuickActionData(
        label: 'OpenVPN',
        subtitle: openvpn.isActive ? 'فعال' : 'آفلاین',
        icon: Icons.vpn_key_rounded,
        colors: const [Color(0xFF6D28D9), Color(0xFF8B5CF6)],
        badgeColor: openvpn.isActive ? AppColors.success : null,
        onTap: () => widget.app.goTab(2),
      ),
      _QuickActionData(
        label: 'سرویس‌ها',
        subtitle: embedded.isConnected ? 'فعال' : 'هسته و منابع',
        icon: Icons.public_rounded,
        colors: const [Color(0xFF0F766E), Color(0xFF2DD4BF)],
        badgeColor: embedded.isConnected ? AppColors.success : null,
        onTap: () => widget.app.goTab(3),
      ),
      _QuickActionData(
        label: 'گزارش‌ها',
        subtitle: 'گزارش و پشتیبانی',
        icon: Icons.terminal_rounded,
        colors: const [Color(0xFF334155), Color(0xFF64748B)],
        onTap: () => widget.app.goTab(4),
      ),
      _QuickActionData(
        label: 'کانفیگ رایگان',
        subtitle: fc.syncing
            ? 'در حال دریافت'
            : fc.summary != null
                ? '${fc.summary!.working} سالم'
                : 'دریافت و تست',
        icon: Icons.auto_awesome_rounded,
        colors: const [Color(0xFFDB2777), Color(0xFFFB7185)],
        badgeColor: fc.syncing ? AppColors.warning : null,
        onTap: _syncFree,
      ),
      _QuickActionData(
        label: 'سرور بعدی',
        subtitle: _serverCount > 1 ? 'تغییر سریع' : 'انتخاب سرور',
        icon: Icons.swap_horiz_rounded,
        colors: const [Color(0xFF059669), Color(0xFF34D399)],
        onTap: _cycleServer,
      ),
      _QuickActionData(
        label: 'تست پینگ',
        subtitle: status == SingBoxConnectionStatus.connected
            ? (_ping == null ? 'اندازه‌گیری' : '${_ping!.ping} ms')
            : 'نیاز به اتصال',
        icon: Icons.speed_rounded,
        colors: const [Color(0xFFD97706), Color(0xFFFBBF24)],
        onTap: _quickPing,
      ),
      _QuickActionData(
        label: 'قطع کامل',
        subtitle: 'همه اتصال‌ها',
        icon: Icons.power_settings_new_rounded,
        colors: const [Color(0xFFBE123C), Color(0xFFFB7185)],
        onTap: _disconnectAll,
      ),
      _QuickActionData(
        label: 'بررسی آپدیت',
        subtitle: updates.isChecking ? 'در حال بررسی' : 'نسخه $kAppVersionName',
        icon: Icons.system_update_rounded,
        colors: const [Color(0xFF1D4ED8), Color(0xFF60A5FA)],
        onTap: _checkUpdates,
      ),
      _QuickActionData(
        label: 'آپدیت خودکار',
        subtitle: fc.autoEnabled ? 'روشن' : 'خاموش',
        icon: Icons.sync_rounded,
        colors: const [Color(0xFF0891B2), Color(0xFF22D3EE)],
        badgeColor: fc.autoEnabled ? AppColors.success : null,
        onTap: _toggleAutoSync,
      ),
      _QuickActionData(
        label: 'پشتیبانی',
        subtitle: 'تماس با ما',
        icon: Icons.support_agent_rounded,
        colors: const [Color(0xFFEA580C), Color(0xFFFB923C)],
        onTap: _showContactDialog,
      ),
      _QuickActionData(
        label: 'گیت‌هاب',
        subtitle: 'کد منبع',
        icon: Icons.code_rounded,
        colors: const [Color(0xFF1E293B), Color(0xFF475569)],
        onTap: () => _openLink(kGithubRepoUrl),
      ),
    ]);
    return actions;
  }

  @override
  Widget build(BuildContext context) {
    return PageBackground(
      child: AnimatedBuilder(
        animation: _listenable,
        builder: (context, _) {
          return StreamBuilder<SingBoxConnectionState>(
            stream: _stateStream,
            initialData: _singBox.state,
            builder: (context, snapshot) {
              final state = snapshot.data ?? SingBoxConnectionState.initial;
              final status = state.status;
              final embedded = widget.app.embedded;
              final connected = status == SingBoxConnectionStatus.connected;
              final transitioning =
                  status == SingBoxConnectionStatus.connecting ||
                  status == SingBoxConnectionStatus.disconnecting;
              final errorText = _toggleError ?? state.error;
              final embeddedError =
                  embedded.phase == EmbeddedPhase.error ? embedded.error : null;
              final actions = _quickActions(status);
              final pages = <List<_QuickActionData>>[];
              for (var i = 0; i < actions.length; i += 8) {
                pages.add(
                  actions.sublist(
                    i,
                    i + 8 > actions.length ? actions.length : i + 8,
                  ),
                );
              }

              return ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.paddingOf(context).top + 10,
                  16,
                  30,
                ),
                children: [
                  _buildHeader(context, status),
                  ListenableBuilder(
                    listenable: widget.app.updates,
                    builder: (context, _) => _UpdateBanner(
                      updates: widget.app.updates,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _HeroCard(
                    status: status,
                    active: _active,
                    busy: _busy ||
                        transitioning ||
                        embedded.isConnecting ||
                        embedded.isStopping,
                    duration: state.duration,
                    onToggle: () => _toggle(status),
                    embedded: embedded,
                  ),
                  if (errorText != null && errorText.trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _ErrorBanner(message: friendlyError(errorText)),
                  ],
                  if (embeddedError != null &&
                      embeddedError.trim().isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _ErrorBanner(message: embeddedError),
                  ],
                  if (widget.app.openvpn.isActive) ...[
                    const SizedBox(height: 12),
                    _OpenVpnBanner(app: widget.app),
                  ],
                  const SizedBox(height: 14),
                  _RadarEntryCard(radar: widget.app.radar, onTap: _openRadar),
                  if (connected) ...[
                    const SizedBox(height: 14),
                    const _StatsCard(),
                    const SizedBox(height: 14),
                    _PingCard(
                      ping: _ping,
                      pinging: _pinging,
                      onPing: _measurePing,
                    ),
                  ],
                  const SizedBox(height: 14),
                  SectionTitle(
                    'دسترسی سریع',
                    subtitle: 'سرویس‌های داخلی، سرورها و ابزارها',
                    trailing: Text(
                      _serverCount == 0
                          ? 'کانفیگی اضافه نشده'
                          : '$_serverCount کانفیگ',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.2,
                    child: _QuickGrid(
                      pages: pages,
                      controller: _gridController,
                      page: _gridPage,
                      onPageChanged: (index) {
                        if (mounted) setState(() => _gridPage = index);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  _QuickSearchPill(
                    count: actions.length,
                    onTap: () => _openQuickSearch(actions),
                  ),
                  const SizedBox(height: 18),
                  const _NoticeCard(),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context, SingBoxConnectionStatus status) {
    final embedded = widget.app.embedded;
    final effectiveStatus = embedded.isConnecting &&
            status == SingBoxConnectionStatus.disconnected
        ? SingBoxConnectionStatus.connecting
        : embedded.isStopping &&
                status == SingBoxConnectionStatus.disconnected
            ? SingBoxConnectionStatus.disconnecting
            : status;
    final (label, color) = switch (effectiveStatus) {
      SingBoxConnectionStatus.connected => ('متصل', AppColors.success),
      SingBoxConnectionStatus.connecting => ('در حال اتصال', AppColors.warning),
      SingBoxConnectionStatus.disconnecting => ('در حال قطع', AppColors.warning),
      SingBoxConnectionStatus.disconnected => ('قطع', AppColors.muted),
    };
    return Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xFF2563EB), Color(0xFF22D3EE)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.35),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Icon(
            Icons.shield_rounded,
            color: Colors.white,
            size: 26,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'SV VPN',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontSize: 22,
                          letterSpacing: 0.2,
                        ),
                  ),
                  const SizedBox(width: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      kAppVersionName,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primaryBright,
                      ),
                    ),
                  ),
                ],
              ),
              Text(
                'اتصال امن، ساده و واقعی',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
        StatusPill(label: label, color: color),
      ],
    );
  }
}

/// Home entry for the Internet Radar: shows the latest suggestion for this
/// network (when there is one) and updates live while the radar measures.
class _RadarEntryCard extends StatelessWidget {
  const _RadarEntryCard({required this.radar, required this.onTap});

  final RadarController radar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: radar,
      builder: (context, _) {
        final run = radar.run;
        final running = radar.running;
        final restoring = radar.restoring;
        RadarSummaryData? summary;
        if (run != null) {
          summary = radarBuildSummary(
            methods: run.methods.values,
            info: radarMethodInfo,
            lineV4: run.line.v4 != FamState.none,
            lineV6: run.line.v6 != FamState.none,
            history: radar.historyFor(run.netKey, excludeRunId: run.id),
          );
        }
        final best = summary?.best;
        final healthy =
            run?.methods.values.where((m) => m.status.healthy).length ?? 0;
        final failed =
            run?.methods.values.where((m) => m.status == RadarStatus.failed).length ??
                0;

        final String subtitle;
        final String trailing;
        if (running) {
          subtitle = 'در حال بررسی روش‌ها روی خط اینترنت شما…';
          trailing = 'در حال بررسی';
        } else if (restoring) {
          subtitle = 'در حال وصل‌کردن دوبارهٔ اتصال قبلی…';
          trailing = 'صبر کن';
        } else if (run != null) {
          final net = run.netLabel.trim().isEmpty ? 'این شبکه' : run.netLabel;
          if (best != null) {
            subtitle = 'بهترین انتخاب روی «$net»: ${radarMethodTitle(best)}';
          } else if (run.finishedAt != null) {
            subtitle = healthy > 0
                ? '$healthy روش سالم و $failed ناموفق — جزئیات را ببین'
                : 'هنوز روشی پیدا نشد؛ ببین هر کدام چرا';
          } else {
            subtitle = 'کدام روش روی اینترنت شما کار می‌کند؟';
          }
          trailing = run.partial ? 'ادامه بده' : 'نتایج';
        } else {
          subtitle = 'کدام روش روی اینترنت شما کار می‌کند؟ در چند دقیقه ببین.';
          trailing = 'شروع';
        }

        return AppCard(
          onTap: onTap,
          radius: 24,
          padding: const EdgeInsets.all(14),
          borderColor: AppColors.cyan.withValues(alpha: 0.32),
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [
              const Color(0xFF4F46E5).withValues(alpha: 0.26),
              const Color(0xFF22D3EE).withValues(alpha: 0.10),
              Colors.white.withValues(alpha: 0.02),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: const LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xFF4F46E5), Color(0xFF22D3EE)],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF4F46E5).withValues(alpha: 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 7),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.radar_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'رادار اینترنت',
                          style: TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: const Text(
                            'جدید',
                            style: TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 9,
                              fontWeight: FontWeight.w600,
                              color: AppColors.cyan,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 11.5, height: 1.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.14),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (running)
                      const SizedBox(
                        width: 11,
                        height: 11,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: AppColors.cyan,
                        ),
                      )
                    else
                      const Icon(
                        Icons.radar_rounded,
                        size: 13,
                        color: AppColors.cyan,
                      ),
                    const SizedBox(width: 5),
                    Text(
                      trailing,
                      style: const TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({required this.updates});

  final UpdateService updates;

  @override
  Widget build(BuildContext context) {
    final info = updates.availableUpdate;
    final downloading = updates.isDownloading;
    final installing = updates.isInstalling;
    final error = updates.error;
    final message = updates.message;
    final visible =
        info != null && (updates.showBanner || downloading || installing);
    if (!visible) return const SizedBox.shrink();

    final percent = updates.progress == null
        ? null
        : (updates.progress! * 100).round();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: AppCard(
        borderColor: AppColors.primary.withValues(alpha: 0.45),
        gradient: LinearGradient(
          colors: [
            AppColors.primary.withValues(alpha: 0.16),
            AppColors.accent.withValues(alpha: 0.10),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    downloading
                        ? Icons.downloading_rounded
                        : Icons.system_update_rounded,
                    color: AppColors.primary,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'برنامه آپدیت دارد',
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        downloading
                            ? 'در حال دانلود نسخهٔ ${info.versionName}…'
                            : installing
                                ? 'در حال آماده‌سازی نصب…'
                                : 'نسخهٔ ${info.versionName} آمادهٔ نصب است',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (!downloading && !installing)
                  TextButton(
                    onPressed: updates.dismissBanner,
                    child: const Text('بعداً'),
                  ),
              ],
            ),
            if (info.changelog.isNotEmpty && !downloading && !installing) ...[
              const SizedBox(height: 8),
              Text(
                info.changelog,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(height: 1.6),
              ),
            ],
            if (downloading) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: updates.progress,
                  minHeight: 7,
                  backgroundColor: AppColors.border,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      updates.totalBytes > 0
                          ? '${percent ?? 0}٪ — ${formatBytes(updates.receivedBytes)} از ${formatBytes(updates.totalBytes)}'
                          : '${formatBytes(updates.receivedBytes)} دانلود شد',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  TextButton(
                    onPressed: updates.cancelDownload,
                    child: const Text('لغو'),
                  ),
                ],
              ),
            ],
            if (installing) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(minHeight: 4),
            ],
            if (message != null && message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                message,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: AppColors.success, height: 1.6),
              ),
            ],
            if (error != null && error.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                error,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: AppColors.danger, height: 1.6),
              ),
            ],
            if (!downloading && !installing) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: updates.downloadAndInstall,
                    icon: const Icon(Icons.system_update_rounded, size: 18),
                    label: Text(error != null ? 'تلاش دوباره' : 'به‌روزرسانی'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'نصب آپدیت ممکن است VPN را قطع کند.',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(fontSize: 10.5),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.status,
    required this.active,
    required this.busy,
    required this.duration,
    required this.onToggle,
    required this.embedded,
  });

  final SingBoxConnectionStatus status;
  final SingBoxServerConfig? active;
  final bool busy;
  final Duration duration;
  final VoidCallback onToggle;
  final EmbeddedCoresService embedded;

  @override
  Widget build(BuildContext context) {
    final embeddedKind = embedded.connectedKind;
    final embeddedStarting = embedded.isConnecting;
    final embeddedStopping = embedded.isStopping;
    final embeddedErrorKind =
        embedded.phase == EmbeddedPhase.error ? embedded.kind : null;
    final connected = status == SingBoxConnectionStatus.connected;
    final connecting =
        status == SingBoxConnectionStatus.connecting || embeddedStarting;
    final disconnecting =
        status == SingBoxConnectionStatus.disconnecting || embeddedStopping;

    final title = switch (status) {
      _ when embeddedStarting =>
        'در حال آماده‌سازی ${embedded.kind?.shortName ?? 'هستهٔ داخلی'}…',
      _ when embeddedStopping => 'در حال قطع اتصال…',
      SingBoxConnectionStatus.connected => 'اتصال برقرار است',
      SingBoxConnectionStatus.connecting => 'در حال اتصال…',
      SingBoxConnectionStatus.disconnecting => 'در حال قطع اتصال…',
      SingBoxConnectionStatus.disconnected => 'آماده اتصال',
    };

    final hint = switch (status) {
      _ when embeddedStarting =>
        embedded.progressText ?? 'لطفاً صبر کن؛ ممکن است چند دقیقه طول بکشد',
      _ when embeddedStopping => 'در حال توقف هستهٔ داخلی…',
      _ when connected && embeddedKind != null =>
        'برای قطع اتصال بزن',
      SingBoxConnectionStatus.connected => 'برای قطع اتصال بزن',
      SingBoxConnectionStatus.connecting => 'لطفاً چند لحظه صبر کن',
      SingBoxConnectionStatus.disconnecting => 'در حال بستن تونل',
      SingBoxConnectionStatus.disconnected =>
        active == null ? 'ابتدا یک کانفیگ اضافه کن' : 'برای اتصال بزن',
    };

    final engineColor = embeddedKind != null
        ? switch (embeddedKind) {
            EmbeddedCoreKind.warp => const Color(0xFFF6821F),
            EmbeddedCoreKind.psiphon => const Color(0xFF38BDF8),
            EmbeddedCoreKind.tor => const Color(0xFFA78BFA),
            EmbeddedCoreKind.geph => const Color(0xFF2DD4BF),
            EmbeddedCoreKind.urnetwork => const Color(0xFF818CF8),
            EmbeddedCoreKind.lantern => const Color(0xFFFB923C),
          }
        : AppColors.primary;

    final engineIcon = embeddedKind != null
        ? switch (embeddedKind) {
            EmbeddedCoreKind.warp => Icons.cloud_rounded,
            EmbeddedCoreKind.psiphon => Icons.vpn_lock_rounded,
            EmbeddedCoreKind.tor => Icons.privacy_tip_rounded,
            EmbeddedCoreKind.geph => Icons.blur_on_rounded,
            EmbeddedCoreKind.urnetwork => Icons.hub_rounded,
            EmbeddedCoreKind.lantern => Icons.wb_twilight_rounded,
          }
        : (embeddedStarting
            ? switch (embedded.kind) {
                EmbeddedCoreKind.warp => Icons.cloud_rounded,
                EmbeddedCoreKind.psiphon => Icons.vpn_lock_rounded,
                EmbeddedCoreKind.tor => Icons.privacy_tip_rounded,
                EmbeddedCoreKind.geph => Icons.blur_on_rounded,
                EmbeddedCoreKind.urnetwork => Icons.hub_rounded,
                EmbeddedCoreKind.lantern => Icons.wb_twilight_rounded,
                null => Icons.shield_rounded,
              }
            : Icons.shield_rounded);

    final String engineTitle;
    if (embeddedKind != null) {
      engineTitle = '${embeddedKind.homeName} • ${embeddedKind.shortName}';
    } else if (embeddedStarting) {
      engineTitle = embedded.kind?.homeName ?? 'هستهٔ داخلی';
    } else if (active != null) {
      engineTitle = '${protocolLabel(active!.protocol)} • ${active!.name}';
    } else {
      engineTitle = 'sing-box • آماده';
    }

    final (statusLabel, statusColor) = connected
        ? ('متصل', AppColors.success)
        : connecting
            ? ('در حال اتصال', AppColors.warning)
            : disconnecting
                ? ('در حال قطع', AppColors.warning)
                : ('آماده', AppColors.muted);

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: connected
              ? const [
                  Color(0xFF12325F),
                  Color(0xFF0B1B38),
                  Color(0xFF070E1E),
                ]
              : const [
                  Color(0xFF16264A),
                  Color(0xFF0C1630),
                  Color(0xFF070D1B),
                ],
        ),
        border: Border.all(
          color: connected
              ? AppColors.primaryBright.withValues(alpha: 0.50)
              : Colors.white.withValues(alpha: 0.14),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: (connected ? AppColors.primary : Colors.black)
                .withValues(alpha: connected ? 0.30 : 0.34),
            blurRadius: connected ? 48 : 28,
            spreadRadius: connected ? 2 : 0,
            offset: const Offset(0, 14),
          ),
          if (connected)
            BoxShadow(
              color: AppColors.cyan.withValues(alpha: 0.10),
              blurRadius: 30,
              offset: const Offset(0, -4),
            ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  color: engineColor.withValues(alpha: 0.16),
                  border: Border.all(
                    color: engineColor.withValues(alpha: 0.35),
                  ),
                ),
                child: Icon(engineIcon, color: engineColor, size: 23),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      engineTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'SV VPN • کنترل یکپارچهٔ تونل',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 10.5,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(label: statusLabel, color: statusColor),
            ],
          ),
          const SizedBox(height: 18),
          GestureDetector(
            // Embedded startup can take minutes (Tor/Geph), so keep the hero
            // button tappable while starting/stopping to allow cancelling.
            onTap: (busy && !embeddedStarting && !embeddedStopping)
                ? null
                : onToggle,
            child: SizedBox(
              width: 178,
              height: 174,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Soft radial halo behind the button.
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOut,
                    width: 174,
                    height: 174,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          (connected ? AppColors.cyan : AppColors.primaryBright)
                              .withValues(alpha: connected ? 0.28 : 0.12),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  // Thin outer orbit ring.
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOut,
                    width: 152,
                    height: 152,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (connected
                              ? AppColors.primary
                              : AppColors.primaryBright)
                          .withValues(alpha: 0.05),
                      border: Border.all(
                        color: (connected
                                ? AppColors.cyan
                                : AppColors.primaryBright)
                            .withValues(alpha: connected ? 0.30 : 0.15),
                      ),
                    ),
                  ),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOut,
                    width: 122,
                    height: 122,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: connected
                          ? const LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [Color(0xFF3B82F6), Color(0xFF22D3EE)],
                            )
                          : const LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [Color(0xFF1E4088), Color(0xFF0F1F42)],
                            ),
                      border: Border.all(
                        color: connected
                            ? Colors.white.withValues(alpha: 0.28)
                            : AppColors.primaryBright
                                .withValues(alpha: 0.45),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: (connected
                                  ? AppColors.primary
                                  : AppColors.primaryBright)
                              .withValues(alpha: connected ? 0.55 : 0.20),
                          blurRadius: connected ? 38 : 24,
                          spreadRadius: connected ? 2 : 0,
                        ),
                      ],
                    ),
                    child: Center(
                      child: busy
                          ? SizedBox(
                              width: 42,
                              height: 42,
                              child: CircularProgressIndicator(
                                strokeWidth: 3.2,
                                color: connected
                                    ? Colors.white
                                    : AppColors.primaryBright,
                              ),
                            )
                          : Icon(
                              connected
                                  ? Icons.power_settings_new_rounded
                                  : Icons.shield_outlined,
                              size: 54,
                              color: connected
                                  ? Colors.white
                                  : AppColors.primaryBright,
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 14),
          if (embeddedKind != null)
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                const InfoBadge(
                  label: 'داخلی و رایگان',
                  icon: Icons.public_rounded,
                  color: AppColors.primary,
                ),
                InfoBadge(
                  label: embeddedKind.shortName,
                  icon: Icons.lan_outlined,
                  color: AppColors.cyan,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    embeddedKind.homeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            )
          else if (embeddedStarting)
            Text(
              embedded.kind?.homeName ?? 'هستهٔ داخلی',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else if (active != null)
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                InfoBadge(
                  label: protocolLabel(active!.protocol),
                  icon: Icons.lan_outlined,
                  color: AppColors.cyan,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 220),
                  child: Text(
                    active!.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            )
          else if (embeddedErrorKind != null)
            Text(
              'آخرین تلاش: ${embeddedErrorKind.homeName}',
              style: Theme.of(context).textTheme.bodySmall,
            )
          else
            Text(
              'سروری انتخاب نشده',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (embeddedStarting) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: embedded.progress == null
                    ? null
                    : (embedded.progress! / 100).clamp(0.0, 1.0),
                minHeight: 5,
                backgroundColor: AppColors.border,
                color: AppColors.primary,
              ),
            ),
          ],
          if (connected || (connecting && !embeddedStarting)) ...[
            const SizedBox(height: 10),
            Text(
              formatDuration(duration),
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: Colors.white,
              ),
            ),
          ],
          if (disconnecting) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(minHeight: 3),
          ],
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText(
              message,
              style: const TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 12.5,
                height: 1.6,
                color: Color(0xFFFECACA),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OpenVpnBanner extends StatelessWidget {
  const _OpenVpnBanner({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final ovpn = app.openvpn;
    return AppCard(
      borderColor: AppColors.accent.withValues(alpha: 0.4),
      color: AppColors.accent.withValues(alpha: 0.08),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const Icon(Icons.lock_rounded, color: AppColors.accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'OpenVPN فعال است',
                  style: TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                Text(
                  ovpn.activeProfile?.name ??
                      (ovpn.isConnecting ? 'در حال اتصال…' : 'متصل'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => app.goTab(2),
            child: const Text('مدیریت'),
          ),
          TextButton(
            onPressed: () => ovpn.disconnect(),
            style: TextButton.styleFrom(foregroundColor: AppColors.danger),
            child: const Text('قطع'),
          ),
        ],
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard();

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<SingBoxConnectionStats>(
      stream: SingBox.instance.watchConnectionStats(),
      builder: (context, snapshot) {
        final s = snapshot.data ?? SingBoxConnectionStats.empty;
        return AppCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                children: [
                  _Metric(
                    icon: Icons.south_rounded,
                    color: AppColors.primary,
                    label: 'دانلود',
                    value: formatSpeed(s.downloadSpeed),
                    sub: formatBytes(s.downloadTotal),
                  ),
                  Container(width: 1, height: 54, color: AppColors.border),
                  _Metric(
                    icon: Icons.north_rounded,
                    color: AppColors.accent,
                    label: 'آپلود',
                    value: formatSpeed(s.uploadSpeed),
                    sub: formatBytes(s.uploadTotal),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  _TinyStat(
                    label: 'اتصالهای فعال',
                    value: '${s.connectionsOut}',
                  ),
                  _TinyStat(label: 'مصرف حافظه', value: formatBytes(s.memory)),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.sub,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String sub;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(label, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            sub,
            textDirection: TextDirection.ltr,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class _TinyStat extends StatelessWidget {
  const _TinyStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(width: 6),
        Text(
          value,
          textDirection: TextDirection.ltr,
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _PingCard extends StatelessWidget {
  const _PingCard({
    required this.ping,
    required this.pinging,
    required this.onPing,
  });

  final SingBoxPingResult? ping;
  final bool pinging;
  final VoidCallback onPing;

  @override
  Widget build(BuildContext context) {
    String text = 'تست تاخیر (پینگ) از طریق سرور فعلی';
    Color color = AppColors.muted;
    if (ping != null) {
      if (ping!.success) {
        text = 'پینگ: ${ping!.ping} میلیثانیه';
        color = AppColors.primary;
      } else {
        text = ping!.errorMessage ?? 'پینگ ناموفق بود';
        color = AppColors.danger;
      }
    }
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(Icons.speed_rounded, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              pinging ? 'در حال اندازهگیری…' : text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: pinging ? AppColors.muted : color,
              ),
            ),
          ),
          IconButton(
            tooltip: 'اندازهگیری مجدد',
            onPressed: pinging ? null : onPing,
            icon: pinging
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }
}

class _QuickActionData {
  const _QuickActionData({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.colors,
    required this.onTap,
    this.badgeColor,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final List<Color> colors;
  final VoidCallback onTap;
  final Color? badgeColor;
}

class _QuickGrid extends StatelessWidget {
  const _QuickGrid({
    required this.pages,
    required this.controller,
    required this.page,
    required this.onPageChanged,
  });

  final List<List<_QuickActionData>> pages;
  final PageController controller;
  final int page;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    if (pages.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        SizedBox(
          height: 212,
          child: PageView.builder(
            controller: controller,
            onPageChanged: onPageChanged,
            itemCount: pages.length,
            itemBuilder: (context, pageIndex) {
              final items = pages[pageIndex];
              final first = items.length > 4 ? items.sublist(0, 4) : items;
              final second = items.length > 4 ? items.sublist(4) : <_QuickActionData>[];
              return Column(
                children: [
                  Expanded(child: _QuickRow(items: first)),
                  const SizedBox(height: 10),
                  Expanded(child: _QuickRow(items: second)),
                ],
              );
            },
          ),
        ),
        if (pages.length > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < pages.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == page ? 20 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i == page
                        ? AppColors.primary
                        : AppColors.borderStrong,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _QuickRow extends StatelessWidget {
  const _QuickRow({required this.items});

  final List<_QuickActionData> items;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < 4; i++)
          Expanded(
            child: i < items.length
                ? _QuickTile(action: items[i])
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.action});

  final _QuickActionData action;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: action.onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: action.colors,
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.20),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: action.colors.first.withValues(alpha: 0.38),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Icon(action.icon, color: Colors.white, size: 26),
                ),
                if (action.badgeColor != null)
                  Positioned(
                    top: -2,
                    right: -2,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: action.badgeColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.bg,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              action.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
            Text(
              action.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 9,
                    height: 1.3,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickSearchPill extends StatelessWidget {
  const _QuickSearchPill({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(99),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [Color(0xCC1B2B4A), Color(0xA6101A30)],
            ),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.30),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(Icons.search_rounded, color: AppColors.cyan, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'جست‌وجوی سریع سرویس‌ها و ابزارها…',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$count',
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryBright,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppColors.bgSoft,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: color, size: 19),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 10.5,
                            ),
                      ),
                      Text(
                        value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection:
                            value.contains('@') ? TextDirection.ltr : null,
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.open_in_new_rounded,
                  size: 16,
                  color: AppColors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          AppColors.primary.withValues(alpha: 0.14),
          AppColors.accent.withValues(alpha: 0.06),
          Colors.white.withValues(alpha: 0.02),
        ],
      ),
      borderColor: AppColors.primary.withValues(alpha: 0.28),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: AppColors.primary.withValues(alpha: 0.16),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.30),
              ),
            ),
            child: const Icon(
              Icons.verified_user_outlined,
              color: AppColors.primaryBright,
              size: 19,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'SV VPN هیچ سرور یا کانفیگ رایگانِ جعلی ندارد. کانفیگ‌های رایگان از منابع عمومی واقعی (Outline/Shadowmere، Mahsa NG، OpenRay، V2ray-Collector، Kingo و کانال‌های تلگرام) دریافت و با تست واقعی فیلتر می‌شوند؛ می‌توانی کانفیگ و اشتراک واقعی خودت را هم اضافه کنی یا از هسته‌های داخلی رایگان WARP، Psiphon، Tor، Geph و Lantern (بدون حساب) و URnetwork (بعد از ساخت حساب) و «رادار اینترنت» برای پیدا کردن روش سالم روی خط خودت استفاده کنی.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(height: 1.7),
            ),
          ),
        ],
      ),
    );
  }
}
