import 'package:flutter/material.dart';
import 'package:sing_box/sing_box.dart';

import '../app_info.dart';
import '../app_state.dart';
import '../services/free_configs_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/screen_header.dart';

/// FLUX: real adaptive public-config feed. Fetches real public sources
/// (Outline/Shadowmere, Amnezia WireGuard, Mahsa NG, OpenRay, V2Ray
/// aggregators, public Telegram channels), tests every candidate with a real
/// HTTP request through its proxy, and keeps only the working ones. Inspired
/// by MLM VPN's FLUX (Original developer: mlmvpn — https://github.com/mlmvpn).
class FluxScreen extends StatefulWidget {
  const FluxScreen({super.key, required this.app});

  final AppState app;

  @override
  State<FluxScreen> createState() => _FluxScreenState();
}

class _FluxScreenState extends State<FluxScreen> {
  final _singBox = SingBox.instance;

  List<SingBoxServerConfig> _configs = const [];
  bool _loadingConfigs = true;
  String? _connectingId;
  FreeConfigsService get _fc => widget.app.freeConfigs;

  @override
  void initState() {
    super.initState();
    _fc.addListener(_onServiceChanged);
    _loadConfigs();
  }

  @override
  void dispose() {
    _fc.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    // The sync saves new configs right before it finishes; refresh when it is
    // no longer running. Cheap enough to run on every notify while syncing is
    // suppressed by the guard below.
    if (!_fc.syncing && mounted) _loadConfigs();
  }

  Future<void> _loadConfigs() async {
    try {
      final all = await _singBox.getServerConfigs();
      final free = all
          .where((c) => c.subscriptionId == FreeConfigsService.subscriptionId)
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _configs = free;
        _loadingConfigs = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingConfigs = false);
    }
  }

  Future<void> _syncNow() async {
    if (_fc.syncing) return;
    final outcome = await _fc.syncNow();
    if (!mounted) return;
    await _loadConfigs();
    if (!mounted || outcome.cancelled) return;
    showAppSnack(context, outcome.message, error: !outcome.success);
  }

  Future<void> _toggleAuto(bool value) async {
    await _fc.setAutoEnabled(value);
    if (mounted) {
      showAppSnack(
        context,
        value
            ? 'بروزرسانی خودکار روزانه روشن شد.'
            : 'بروزرسانی خودکار خاموش شد.',
      );
    }
  }

  Future<void> _addChannel() async {
    if (_fc.syncing) {
      showAppSnack(context, 'اول صبر کن بروزرسانی فعلی تمام شود.');
      return;
    }
    final input = await promptText(
      context,
      title: 'افزودن کانال عمومی تلگرام',
      hint: '@channel_username یا https://t.me/channel_username',
      helper:
          'فقط کانال‌های عمومی بدون نیاز به ورود به حساب خوانده می‌شوند. برای کانال خصوصی، پست را از تلگرام به SV VPN اشتراک‌گذاری (Share) کن.',
      confirmLabel: 'افزودن',
    );
    if (input == null || !mounted) return;
    final error = await _fc.addTelegramChannel(input);
    if (!mounted) return;
    if (error != null) {
      showAppSnack(context, error, error: true);
      return;
    }
    showAppSnack(context, 'کانال اضافه شد؛ در حال دریافت و تست کانفیگ‌ها…');
    await _syncNow();
  }

  Future<void> _removeChannel(String channel) async {
    if (_fc.syncing) {
      showAppSnack(context, 'اول صبر کن بروزرسانی فعلی تمام شود.');
      return;
    }
    final ok = await confirmAction(
      context,
      title: 'حذف کانال',
      message: 'کانال @$channel از فهرست منابع حذف شود؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _fc.removeTelegramChannel(channel);
    if (mounted) showAppSnack(context, 'کانال @$channel حذف شد.');
  }

  Future<void> _clear() async {
    if (_fc.syncing) return;
    final ok = await confirmAction(
      context,
      title: 'حذف کانفیگ‌های رایگان',
      message:
          'همهٔ کانفیگ‌های ذخیره‌شدهٔ FLUX حذف شوند؟ منابع و تنظیمات دست‌نخورده می‌مانند.',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _fc.clear();
    if (!mounted) return;
    await _loadConfigs();
    if (mounted) showAppSnack(context, 'کانفیگ‌های رایگان حذف شدند.');
  }

  Future<void> _connectConfig(SingBoxServerConfig server) async {
    if (_connectingId != null) return;
    setState(() => _connectingId = server.id);
    _fc.cancelForConnection();
    try {
      if (widget.app.embedded.isActive) {
        await widget.app.embedded.stopForOtherMode();
      }
      if (widget.app.openvpn.isActive) {
        await widget.app.openvpn.disconnect();
      }
      await _singBox.setActiveServerConfig(server.id);
      await _singBox.requestNotificationPermission();
      await _singBox.connectToServer(server);
      if (mounted) {
        showAppSnack(context, 'اتصال به «${server.name}» برقرار شد');
      }
    } on SingBoxPermissionException {
      if (mounted) showAppSnack(context, 'دسترسی VPN داده نشد.', error: true);
    } on SingBoxException catch (e) {
      if (mounted) showAppSnack(context, friendlyError(e.message), error: true);
    } catch (e) {
      if (mounted) {
        showAppSnack(context, friendlyError(e.toString()), error: true);
      }
    } finally {
      if (mounted) setState(() => _connectingId = null);
      widget.app.serversChanged();
    }
  }

  String _phaseLabel(FreeSyncPhase phase) => switch (phase) {
        FreeSyncPhase.fetching => 'در حال دریافت منابع عمومی…',
        FreeSyncPhase.testing => 'در حال تست واقعی کانفیگ‌ها از طریق پروکسی…',
        FreeSyncPhase.saving => 'در حال ذخیرهٔ کانفیگ‌های سالم…',
        FreeSyncPhase.idle => _fc.syncing ? 'در حال اجرا…' : 'آماده',
      };

  String _time(DateTime? value) {
    if (value == null) return '—';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${value.year}/${two(value.month)}/${two(value.day)} ${two(value.hour)}:${two(value.minute)}';
  }

  Widget _metric(String label, String value, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceHigh.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 10,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: color ?? AppColors.onSurface,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: PageBackground(
        child: SafeArea(
          child: ListenableBuilder(
            listenable: _fc,
            builder: (context, _) {
              final syncing = _fc.syncing;
              final phase = _fc.phase;
              final summary = _fc.summary;
              final customChannels = _fc.telegramChannels;
              final total = _fc.total;
              final tested = _fc.tested;
              final progress = total > 0 ? tested / total : null;
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                children: [
                  SubScreenHeader(
                    title: 'FLUX — کانفیگ رایگان تطبیقی',
                    subtitle: 'دریافت از منابع عمومی، تست واقعی و ذخیرهٔ سالم‌ها',
                    trailing: IconButton(
                      tooltip: 'به‌روزرسانی فهرست',
                      onPressed: _loadingConfigs ? null : _loadConfigs,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ),
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.auto_awesome_rounded,
                          color: AppColors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'FLUX مثل موتور تطبیقی MLM VPN عمل می‌کند: هر بار از منابع عمومی واقعی (Outline/Shadowmere، Amnezia WireGuard، Mahsa NG، OpenRay، تجمیع‌کننده‌های V2Ray و کانال‌های عمومی تلگرام) کانفیگ می‌گیرد، همه را با یک درخواست HTTP واقعی از داخل پروکسی تست می‌کند و فقط کانفیگ‌های سالم را ذخیره می‌کند. هیچ کانفیگ یا سرور جعلی ساخته نمی‌شود و کانفیگ‌های عمومی ممکن است ناپایدار یا ناشناس باشند.\n\nالهام‌گرفته از FLUX در MLM VPN — Original developer: mlmvpn — https://github.com/mlmvpn',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  height: 1.8,
                                ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(13),
                              ),
                              child: syncing
                                  ? const Padding(
                                      padding: EdgeInsets.all(10),
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.4,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.bolt_rounded,
                                      color: AppColors.primary,
                                    ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    syncing ? _phaseLabel(phase) : 'آماده',
                                    style: const TextStyle(
                                      fontFamily: 'Vazirmatn',
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'آخرین همگام‌سازی موفق: ${_time(_fc.lastSync)} • آخرین تلاش: ${_time(_fc.lastAttempt)}',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (syncing) ...[
                          const SizedBox(height: 12),
                          LinearProgressIndicator(
                            value: progress,
                            minHeight: 6,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            total > 0
                                ? 'تست‌شده $tested از $total • ${_fc.working} سالم • منابع ${_fc.sourcesDone}/${_fc.sourcesTotal}'
                                : 'منابع دریافت‌شده: ${_fc.sourcesDone} از ${_fc.sourcesTotal}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                        if (_fc.error != null && !syncing) ...[
                          const SizedBox(height: 10),
                          Text(
                            _fc.error!,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: AppColors.danger, height: 1.7),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _metric(
                              'کانفیگ سالم',
                              summary == null ? '—' : '${summary.working}',
                              color: (summary?.working ?? 0) > 0
                                  ? AppColors.success
                                  : AppColors.muted,
                            ),
                            _metric(
                              'تست‌شده',
                              summary == null ? '—' : '${summary.tested}',
                            ),
                            _metric(
                              'منابع موفق',
                              summary == null
                                  ? '—'
                                  : '${summary.sourcesOk}/${summary.sourcesTotal}',
                            ),
                            _metric(
                              'کاندید',
                              summary == null ? '—' : '${summary.candidates}',
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: syncing ? null : _syncNow,
                            icon: syncing
                                ? const SizedBox(
                                    width: 17,
                                    height: 17,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded),
                            label: Text(
                              syncing
                                  ? 'در حال دریافت و تست…'
                                  : summary == null
                                      ? 'دریافت و تست کانفیگ‌های رایگان'
                                      : 'همگام‌سازی دوباره',
                            ),
                          ),
                        ),
                        if (syncing) ...[
                          const SizedBox(height: 8),
                          Text(
                            'برای شروع اتصال VPN، همگام‌سازی به‌طور خودکار متوقف می‌شود؛ برای توقف دستی می‌توانی اتصال را شروع کنی.',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontSize: 10.5),
                          ),
                        ],
                        const SizedBox(height: 6),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _fc.autoEnabled,
                          onChanged: syncing ? null : _toggleAuto,
                          title: const Text(
                            'بروزرسانی خودکار روزانه',
                            style: TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            'فقط وقتی هیچ VPN فعال نیست، منابع دوباره دریافت و تست می‌شوند.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.forum_rounded,
                              color: AppColors.cyan,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'کانال‌های تلگرام',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: syncing ? null : _addChannel,
                              icon: const Icon(Icons.add_rounded, size: 17),
                              label: const Text('افزودن'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'کانال‌های عمومی داخلی: ${FreeConfigsService.builtinTelegramChannels.map((c) => '@$c').join('، ')}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (customChannels.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final channel in customChannels)
                            Row(
                              children: [
                                Icon(
                                  _fc.failedTelegramChannels.contains(channel)
                                      ? Icons.error_outline_rounded
                                      : Icons.send_rounded,
                                  size: 16,
                                  color: _fc.failedTelegramChannels
                                          .contains(channel)
                                      ? AppColors.warning
                                      : AppColors.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '@$channel${_fc.failedTelegramChannels.contains(channel) ? ' (در آخرین همگام‌سازی در دسترس نبود)' : ''}',
                                    textDirection: TextDirection.ltr,
                                    style: const TextStyle(
                                      fontFamily: 'Vazirmatn',
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'حذف',
                                  onPressed: syncing
                                      ? null
                                      : () => _removeChannel(channel),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: AppColors.muted,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SectionTitle(
                    'کانفیگ‌های ذخیره‌شده',
                    subtitle: _loadingConfigs
                        ? 'در حال خواندن…'
                        : '${_configs.length} کانفیگ رایگان در sing-box',
                    trailing: _configs.isEmpty
                        ? null
                        : TextButton.icon(
                            onPressed: syncing ? null : _clear,
                            icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                            label: const Text('پاک کردن'),
                          ),
                  ),
                  if (_loadingConfigs)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_configs.isEmpty)
                    const EmptyState(
                      icon: Icons.auto_awesome_rounded,
                      title: 'هنوز کانفیگ رایگانی ذخیره نشده',
                      message:
                          'دکمهٔ «دریافت و تست کانفیگ‌های رایگان» را بزن. FLUX منابع واقعی را می‌گیرد و هر کاندید را از داخل پروکسی تست می‌کند؛ فقط کانفیگ‌هایی که واقعاً جواب دهند ذخیره می‌شوند.',
                    )
                  else
                    for (final config in _configs)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: AppCard(
                          padding: const EdgeInsets.all(12),
                          radius: 16,
                          child: Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: AppColors.primary.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.auto_awesome_rounded,
                                  color: AppColors.primary,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      config.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'Vazirmatn',
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '${config.protocol.toUpperCase()} • ${config.server.isEmpty ? '—' : config.server}${config.port > 0 ? ':$config.port' : ''}',
                                      textDirection: TextDirection.ltr,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 10.5,
                                        color: AppColors.muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                onPressed: _connectingId != null
                                    ? null
                                    : () => _connectConfig(config),
                                icon: _connectingId == config.id
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.power_settings_new_rounded, size: 16),
                                label: const Text('اتصال'),
                              ),
                            ],
                          ),
                        ),
                      ),
                  const SizedBox(height: 12),
                  Text(
                    'SV VPN $kAppVersionName • منابع عمومی از جمله Outline/Shadowmere، Amnezia WireGuard، Mahsa NG، OpenRay و تجمیع‌کننده‌های V2Ray — بدون هیچ سرور اختصاصی جعلی.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 10.5,
                          height: 1.7,
                        ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
