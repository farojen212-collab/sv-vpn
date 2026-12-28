import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sing_box/sing_box.dart';

import '../app_state.dart';
import '../services/embedded_cores_service.dart';
import '../services/update_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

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

              return ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.paddingOf(context).top + 10,
                  16,
                  28,
                ),
                children: [
                  _buildHeader(context, status),
                  ListenableBuilder(
                    listenable: widget.app.updates,
                    builder: (context, _) => _UpdateBanner(
                      updates: widget.app.updates,
                    ),
                  ),
                  const SizedBox(height: 18),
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
                  const SizedBox(height: 20),
                  SectionTitle(
                    'دسترسی سریع',
                    trailing: Text(
                      _serverCount == 0
                          ? 'هنوز کانفیگی اضافه نشده'
                          : '$_serverCount کانفیگ ذخیره شده',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  _QuickActions(app: widget.app),
                  const SizedBox(height: 16),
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
      SingBoxConnectionStatus.connected => ('متصل', AppColors.primary),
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
            borderRadius: BorderRadius.circular(15),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [AppColors.primary, AppColors.accent],
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.25),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Icon(
            Icons.shield_rounded,
            color: Color(0xFF042F2E),
            size: 26,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SV VPN',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontSize: 22,
                      letterSpacing: 0.2,
                    ),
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

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: connected
              ? [
                  const Color(0xFF0F2A2E),
                  const Color(0xFF0B1628),
                ]
              : [
                  const Color(0xFF111D35),
                  const Color(0xFF0A1222),
                ],
        ),
        border: Border.all(
          color: connected
              ? AppColors.primary.withValues(alpha: 0.55)
              : AppColors.border,
          width: 1.2,
        ),
        boxShadow: connected
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.18),
                  blurRadius: 42,
                  spreadRadius: 2,
                ),
              ]
            : null,
      ),
      child: Column(
        children: [
          GestureDetector(
            // Embedded startup can take minutes (Tor), so keep the hero button
            // tappable while it is starting/stopping to allow cancelling.
            onTap: (busy && !embeddedStarting && !embeddedStopping)
                ? null
                : onToggle,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOut,
              width: 134,
              height: 134,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: connected
                    ? const LinearGradient(
                        begin: Alignment.topRight,
                        end: Alignment.bottomLeft,
                        colors: [AppColors.primary, AppColors.cyan],
                      )
                    : null,
                color: connected ? null : const Color(0xFF14233F),
                border: Border.all(
                  color: connected
                      ? Colors.transparent
                      : AppColors.primary.withValues(alpha: 0.45),
                  width: 2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: (connected ? AppColors.primary : AppColors.cyan)
                        .withValues(alpha: connected ? 0.45 : 0.14),
                    blurRadius: connected ? 36 : 24,
                    spreadRadius: connected ? 2 : 0,
                  ),
                ],
              ),
              child: Center(
                child: busy
                    ? SizedBox(
                        width: 44,
                        height: 44,
                        child: CircularProgressIndicator(
                          strokeWidth: 3.2,
                          color: connected
                              ? const Color(0xFF042F2E)
                              : AppColors.primary,
                        ),
                      )
                    : Icon(
                        connected
                            ? Icons.power_settings_new_rounded
                            : Icons.shield_outlined,
                        size: 58,
                        color: connected
                            ? const Color(0xFF042F2E)
                            : AppColors.primary,
                      ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            hint,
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
              embeddedKind?.homeName ??
                  'هستهٔ داخلی ${embedded.kind?.shortName ?? ''}',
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

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    final ovpn = app.openvpn;
    return Row(
      children: [
        Expanded(
          child: _QuickAction(
            icon: Icons.dns_rounded,
            color: AppColors.cyan,
            title: 'سرورها',
            subtitle: 'کانفیگ و اشتراک',
            onTap: () => app.goTab(1),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _QuickAction(
            icon: Icons.vpn_key_rounded,
            color: AppColors.accent,
            title: 'OpenVPN',
            subtitle: ovpn.isActive ? 'فعال' : 'آفلاین',
            highlight: ovpn.isActive,
            onTap: () => app.goTab(2),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _QuickAction(
            icon: Icons.public_rounded,
            color: AppColors.primary,
            title: 'سرویس‌های داخلی',
            subtitle: app.embedded.isConnected
                ? 'فعال'
                : app.embedded.isConnecting || app.embedded.isStopping
                    ? 'در حال آماده‌سازی'
                    : 'WARP، Psiphon، Tor',
            highlight: app.embedded.isActive,
            onTap: () => app.goTab(3),
          ),
        ),
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      borderColor: highlight ? color.withValues(alpha: 0.45) : null,
      child: Column(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(height: 10),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.primary.withValues(alpha: 0.05),
      borderColor: AppColors.primary.withValues(alpha: 0.18),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.verified_user_outlined, color: AppColors.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'SV VPN هیچ سرور یا کانفیگ رایگانِ جعلی ندارد. کانفیگهای رایگان از منابع عمومی و کانالهای تلگرامی دریافت و با تست واقعی فیلتر میشوند؛ میتوانی کانفیگ و اشتراک واقعی خودت را هم اضافه کنی یا از سرویس‌های داخلی رایگان WARP، Psiphon و Tor (بدون حساب) در تب «سرویس‌ها» استفاده کنی.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
            ),
          ),
        ],
      ),
    );
  }
}
