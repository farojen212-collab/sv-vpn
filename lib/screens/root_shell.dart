import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sing_box/sing_box.dart';

import '../app_state.dart';
import '../services/free_configs_service.dart';
import '../services/native_bridge.dart';
import '../theme.dart';
import '../widgets/ambient_background.dart';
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
    required this.colors,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final List<Color> colors;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutBack,
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  gradient: selected
                      ? LinearGradient(
                          begin: Alignment.topRight,
                          end: Alignment.bottomLeft,
                          colors: colors,
                        )
                      : null,
                  color: selected ? null : Colors.white.withValues(alpha: 0.06),
                  border: Border.all(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.28)
                        : Colors.white.withValues(alpha: 0.10),
                  ),
                  boxShadow: selected
                      ? [
                          BoxShadow(
                            color: colors.last.withValues(alpha: 0.45),
                            blurRadius: 16,
                            offset: const Offset(0, 6),
                          ),
                        ]
                      : null,
                ),
                child: Icon(
                  icon,
                  size: 21,
                  color: selected ? Colors.white : AppColors.muted,
                ),
              ),
              const SizedBox(height: 4),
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
          child: Stack(
            children: [
              Positioned.fill(child: _ShellAmbient(app: _app)),
              Scaffold(
                backgroundColor: Colors.transparent,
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
                    padding: const EdgeInsets.fromLTRB(6, 7, 6, 5),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xE61B2945), Color(0xE60A1122)],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.10),
                          blurRadius: 28,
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
                          colors: const [
                            Color(0xFF3B82F6),
                            Color(0xFF22D3EE),
                          ],
                        ),
                        _NavPillItem(
                          icon: Icons.dns_rounded,
                          label: 'سرورها',
                          selected: tab == 1,
                          onTap: () => _app.goTab(1),
                          colors: const [
                            Color(0xFF0EA5E9),
                            Color(0xFF6366F1),
                          ],
                        ),
                        _NavPillItem(
                          icon: Icons.vpn_key_rounded,
                          label: 'OpenVPN',
                          selected: tab == 2,
                          onTap: () => _app.goTab(2),
                          colors: const [
                            Color(0xFF8B5CF6),
                            Color(0xFFD946EF),
                          ],
                        ),
                        _NavPillItem(
                          icon: Icons.public_rounded,
                          label: 'سرویس‌ها',
                          selected: tab == 3,
                          onTap: () => _app.goTab(3),
                          colors: const [
                            Color(0xFF10B981),
                            Color(0xFF14B8A6),
                          ],
                        ),
                        _NavPillItem(
                          icon: Icons.terminal_rounded,
                          label: 'گزارش‌ها',
                          selected: tab == 4,
                          onTap: () => _app.goTab(4),
                          colors: const [
                            Color(0xFFF59E0B),
                            Color(0xFFFB923C),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Paints the animated backdrop and updates its palette with the connection
/// state, without rebuilding the tabs above it.
class _ShellAmbient extends StatefulWidget {
  const _ShellAmbient({required this.app});

  final AppState app;

  @override
  State<_ShellAmbient> createState() => _ShellAmbientState();
}

class _ShellAmbientState extends State<_ShellAmbient> {
  late final Stream<SingBoxConnectionState> _stateStream;
  StreamSubscription<SingBoxConnectionState>? _stateSub;
  late Listenable _listen;
  SingBoxConnectionStatus _status = SingBox.instance.status;

  @override
  void initState() {
    super.initState();
    _stateStream = SingBox.instance.watchConnectionState();
    _listen = _buildListenable();
    _stateSub = _stateStream.listen((state) {
      if (!mounted || state.status == _status) return;
      setState(() => _status = state.status);
    });
  }

  Listenable _buildListenable() => Listenable.merge([
        widget.app.embedded,
        widget.app.openvpn,
        widget.app.radar,
      ]);

  @override
  void didUpdateWidget(covariant _ShellAmbient oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.app != widget.app) {
      _listen = _buildListenable();
    }
  }

  static List<Color> _paletteFor({required bool connected, required bool busy}) {
    if (connected) {
      return const [
        Color(0x6634D399),
        Color(0x6622D3EE),
        Color(0x553B82F6),
        Color(0x4D8B5CF6),
        Color(0x14FFFFFF),
      ];
    }
    if (busy) {
      return const [
        Color(0x66F59E0B),
        Color(0x55FB7185),
        Color(0x553B82F6),
        Color(0x4D8B5CF6),
        Color(0x14FFFFFF),
      ];
    }
    return const [
      Color(0x664A7DFF),
      Color(0x557C3AED),
      Color(0x5538BDF8),
      Color(0x4D22D3EE),
      Color(0x12FFFFFF),
    ];
  }

  @override
  void dispose() {
    _stateSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _listen,
      builder: (context, _) {
        final embedded = widget.app.embedded;
        final openvpn = widget.app.openvpn;
        final radar = widget.app.radar;
        final connected = _status == SingBoxConnectionStatus.connected ||
            embedded.isConnected ||
            openvpn.isConnected;
        final busy = _status == SingBoxConnectionStatus.connecting ||
            _status == SingBoxConnectionStatus.disconnecting ||
            embedded.isConnecting ||
            embedded.isStopping ||
            openvpn.isConnecting ||
            radar.running ||
            radar.restoring;
        return AmbientBackground(
          colors: _paletteFor(connected: connected, busy: busy),
        );
      },
    );
  }
}
