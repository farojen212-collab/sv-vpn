import 'package:flutter/material.dart';
import 'package:sing_box/sing_box.dart';

import '../app_state.dart';
import '../services/free_configs_service.dart';
import '../services/native_bridge.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'home_tab.dart';
import 'logs_tab.dart';
import 'openvpn_tab.dart';
import 'servers_tab.dart';
import 'services_tab.dart';

class _NavPillItem extends StatelessWidget {
  const _NavPillItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      AppColors.primary.withValues(alpha: 0.30),
                      AppColors.primary.withValues(alpha: 0.12),
                    ],
                  )
                : null,
            border: Border.all(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.45)
                  : Colors.transparent,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 21,
                color: selected ? Colors.white : AppColors.muted,
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 9.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? Colors.white : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key, required this.app});

  final AppState app;

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> with WidgetsBindingObserver {
  AppState get _app => widget.app;
  bool _consumingShare = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NativeBridge.setSharedTextListener(_onSharedTextNotification);
    WidgetsBinding.instance.addPostFrameCallback((_) => _consumeSharedText());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    NativeBridge.setSharedTextListener(null);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _consumeSharedText();
    }
  }

  void _onSharedTextNotification() {
    _consumeSharedText();
  }

  Future<void> _consumeSharedText() async {
    if (_consumingShare) return;
    _consumingShare = true;
    try {
      final text = await NativeBridge.consumeSharedText();
      if (!mounted || text == null || text.trim().isEmpty) return;
      await _promptSharedImport(text);
    } finally {
      _consumingShare = false;
    }
  }

  Future<void> _promptSharedImport(String text) async {
    final content = FreeConfigsService.parseSharedContent(text);
    if (content.isEmpty) {
      showAppSnack(
        context,
        'در متن اشتراک‌گذاری‌شده کانفیگ یا لینک اشتراکی پیدا نشد.',
        error: true,
      );
      return;
    }

    final selectedUrls = content.subscriptionUrls.toSet();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('افزودن از تلگرام'),
            content: SizedBox(
              width: double.maxFinite,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (content.configLinks.isNotEmpty) ...[
                      Text(
                        '${content.configLinks.length} کانفیگ پیدا شد و به سرورهای SV VPN اضافه می‌شود.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          height: 1.7,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (content.subscriptionUrls.isNotEmpty) ...[
                      Text(
                        'لینک‌های اشتراک پیدا شده (هر کدام را نمی‌خواهی بردار):',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          height: 1.7,
                        ),
                      ),
                      for (final url in content.subscriptionUrls)
                        CheckboxListTile(
                          value: selectedUrls.contains(url),
                          onChanged: (value) {
                            setDialogState(() {
                              if (value == true) {
                                selectedUrls.add(url);
                              } else {
                                selectedUrls.remove(url);
                              }
                            });
                          },
                          title: Text(
                            url,
                            textDirection: TextDirection.ltr,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('انصراف'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('افزودن به سرورها'),
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final singBox = SingBox.instance;
    var configAdded = 0;
    var subsAdded = 0;
    var failedUrls = 0;
    if (content.configLinks.isNotEmpty) {
      try {
        final imported = await singBox.importServerConfigs(
          content.configLinks.join('\n'),
        );
        configAdded = imported.length;
      } catch (_) {}
    }
    for (final url in selectedUrls) {
      try {
        await singBox.addSubscription(url);
        subsAdded++;
      } catch (_) {
        failedUrls++;
      }
    }
    try {
      if (await singBox.getActiveServerConfig() == null) {
        final servers = await singBox.getServerConfigs();
        if (servers.isNotEmpty) {
          await singBox.setActiveServerConfig(servers.first.id);
        }
      }
    } catch (_) {}
    _app.serversChanged();
    if (configAdded + subsAdded > 0) _app.goTab(1);
    if (!mounted) return;

    final parts = <String>[
      if (configAdded > 0) '$configAdded سرور از کانفیگ‌ها',
      if (subsAdded > 0) '$subsAdded اشتراک',
      if (failedUrls > 0) '$failedUrls لینک ناموفق',
    ];
    if (configAdded + subsAdded == 0) {
      showAppSnack(
        context,
        failedUrls > 0
            ? 'لینک‌های اشتراک دریافت نشدند و کانفیگ قابل‌افزودنی پیدا نشد.'
            : 'کانفیگ قابل‌افزودنی پیدا نشد یا نامعتبر بود.',
        error: true,
      );
    } else {
      showAppSnack(context, '${parts.join(' • ')} اضافه شد.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _app,
      builder: (context, _) {
        final tab = _app.tab;
        return PopScope(
          canPop: tab == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && tab != 0) _app.goTab(0);
          },
          child: Scaffold(
            backgroundColor: AppColors.bg,
            body: IndexedStack(
              index: tab,
              children: [
                HomeTab(app: _app),
                ServersTab(app: _app),
                OpenVpnTab(app: _app),
                ServicesTab(app: _app),
                LogsTab(app: _app),
              ],
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.97),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: AppColors.borderStrong),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.45),
                      blurRadius: 26,
                      offset: const Offset(0, 10),
                    ),
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.08),
                      blurRadius: 24,
                      spreadRadius: 1,
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    _NavPillItem(
                      icon: Icons.shield_rounded,
                      label: 'اتصال',
                      selected: tab == 0,
                      onTap: () => _app.goTab(0),
                    ),
                    _NavPillItem(
                      icon: Icons.dns_rounded,
                      label: 'سرورها',
                      selected: tab == 1,
                      onTap: () => _app.goTab(1),
                    ),
                    _NavPillItem(
                      icon: Icons.vpn_key_rounded,
                      label: 'OpenVPN',
                      selected: tab == 2,
                      onTap: () => _app.goTab(2),
                    ),
                    _NavPillItem(
                      icon: Icons.public_rounded,
                      label: 'سرویس‌ها',
                      selected: tab == 3,
                      onTap: () => _app.goTab(3),
                    ),
                    _NavPillItem(
                      icon: Icons.terminal_rounded,
                      label: 'گزارش‌ها',
                      selected: tab == 4,
                      onTap: () => _app.goTab(4),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
