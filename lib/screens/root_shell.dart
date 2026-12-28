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
            bottomNavigationBar: DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: NavigationBar(
                selectedIndex: tab,
                onDestinationSelected: _app.goTab,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.shield_outlined),
                    selectedIcon: Icon(Icons.shield_rounded),
                    label: 'اتصال',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.dns_outlined),
                    selectedIcon: Icon(Icons.dns_rounded),
                    label: 'سرورها',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.vpn_key_outlined),
                    selectedIcon: Icon(Icons.vpn_key_rounded),
                    label: 'OpenVPN',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.public_outlined),
                    selectedIcon: Icon(Icons.public_rounded),
                    label: 'سرویس‌ها',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.terminal_outlined),
                    selectedIcon: Icon(Icons.terminal_rounded),
                    label: 'گزارش‌ها',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
