import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sing_box/sing_box.dart';

import '../app_state.dart';
import '../services/free_configs_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

enum _ServerFilter { all, mine, free }

class ServersTab extends StatefulWidget {
  const ServersTab({super.key, required this.app});

  final AppState app;

  @override
  State<ServersTab> createState() => _ServersTabState();
}

class _ServersTabState extends State<ServersTab> {
  final _singBox = SingBox.instance;

  List<SingBoxServerConfig> _servers = const [];
  List<SingBoxSubscription> _subscriptions = const [];
  String? _activeId;
  final Map<String, SingBoxPingResult> _pings = {};
  StreamSubscription<SingBoxPingResult>? _pingSub;
  bool _working = false;
  bool _pinging = false;
  String? _connectingId;
  int _reloadSeq = 0;
  int _lastRevision = -1;
  int _lastTab = -1;
  _ServerFilter _filter = _ServerFilter.all;

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_onAppChanged);
    _reload();
  }

  @override
  void dispose() {
    widget.app.removeListener(_onAppChanged);
    _pingSub?.cancel();
    super.dispose();
  }

  void _onAppChanged() {
    final revision = widget.app.serversRevision;
    final tab = widget.app.tab;
    final entered = tab == 1 && _lastTab != 1;
    _lastTab = tab;
    if (revision != _lastRevision || entered) {
      _lastRevision = revision;
      _reload();
    }
  }

  Future<void> _reload() async {
    final seq = ++_reloadSeq;
    try {
      final servers = await _singBox.getServerConfigs();
      final subs = await _singBox.getSubscriptions();
      final active = await _singBox.getActiveServerConfig();
      if (!mounted || seq != _reloadSeq) return;
      setState(() {
        _servers = servers;
        _subscriptions = subs;
        _activeId = active?.id;
      });
    } catch (_) {}
  }

  Future<void> _mutated() async {
    // serversChanged() notifies this tab (via _onAppChanged) and the other
    // tabs, so the list is reloaded exactly once.
    widget.app.serversChanged();
  }

  Future<void> _selectFirstIfNone() async {
    if (await _singBox.getActiveServerConfig() != null) return;
    final servers = await _singBox.getServerConfigs();
    if (servers.isNotEmpty) {
      await _singBox.setActiveServerConfig(servers.first.id);
    }
  }

  static bool _isSubscriptionUrl(String text) {
    if (text.contains('\n')) return false;
    final uri = Uri.tryParse(text);
    return uri != null &&
        (uri.isScheme('http') || uri.isScheme('https')) &&
        uri.path.length > 1;
  }

  static bool _isFree(SingBoxServerConfig server) =>
      server.subscriptionId == FreeConfigsService.subscriptionId;

  void _setWorking(bool value) {
    if (mounted) setState(() => _working = value);
  }

  List<SingBoxServerConfig> _visibleServers() {
    final freeCount = _servers.where(_isFree).length;
    final filter = (_filter == _ServerFilter.free && freeCount == 0)
        ? _ServerFilter.all
        : _filter;
    return switch (filter) {
      _ServerFilter.all => _servers,
      _ServerFilter.mine => _servers.where((s) => !_isFree(s)).toList(),
      _ServerFilter.free => _servers.where(_isFree).toList(),
    };
  }

  Future<void> _addSubscriptionCore(String url) async {
    try {
      final subscription = await _singBox.addSubscription(url);
      if (!mounted) return;
      showAppSnack(
        context,
        'اشتراک «${subscription.name}» اضافه شد: ${subscription.serverCount} سرور',
      );
      await _selectFirstIfNone();
    } on SingBoxSubscriptionException catch (e) {
      if (mounted) {
        showAppSnack(context, 'دریافت اشتراک ناموفق بود: ${e.message}', error: true);
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'دریافت اشتراک ناموفق بود: $e', error: true);
      }
    }
  }

  Future<void> _updateSubscription(SingBoxSubscription subscription) async {
    if (_working) return;
    _setWorking(true);
    try {
      final updated = await _singBox.updateSubscription(subscription.id);
      if (mounted) {
        showAppSnack(context, '«${updated.name}» به‌روز شد: ${updated.serverCount} سرور');
      }
    } on SingBoxSubscriptionException catch (e) {
      if (mounted) {
        showAppSnack(context, 'به‌روزرسانی ناموفق بود: ${e.message}', error: true);
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'به‌روزرسانی ناموفق بود: $e', error: true);
      }
    } finally {
      _setWorking(false);
      await _mutated();
    }
  }

  Future<void> _updateAllSubscriptions() async {
    if (_working || _subscriptions.isEmpty) return;
    _setWorking(true);
    try {
      final updated = await _singBox.updateSubscriptions();
      if (mounted) {
        showAppSnack(
          context,
          '${updated.length} اشتراک از ${_subscriptions.length} اشتراک به‌روز شد',
          error: updated.length < _subscriptions.length,
        );
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'به‌روزرسانی اشتراک‌ها ناموفق بود: $e', error: true);
      }
    } finally {
      _setWorking(false);
      await _mutated();
    }
  }

  Future<void> _import(String content) async {
    if (_working) return;
    final trimmed = content.trim();
    if (trimmed.isEmpty) return;
    _setWorking(true);
    try {
      if (_isSubscriptionUrl(trimmed)) {
        await _addSubscriptionCore(trimmed);
        return;
      }
      if (trimmed.startsWith('{')) {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map<String, dynamic>) {
          final isFull =
              decoded.containsKey('outbounds') ||
              decoded.containsKey('endpoints') ||
              decoded.containsKey('inbounds');
          final defaultName = isFull ? 'کانفیگ اختصاصی' : 'پروفایل دستی';
          final name =
              await promptText(
                context,
                title: 'نام پروفایل',
                hint: defaultName,
                initial: '',
              ) ??
              '';
          final id = 'json-${DateTime.now().millisecondsSinceEpoch}';
          final server = isFull
              ? SingBoxServerConfig.fromFullConfig(
                  trimmed,
                  id: id,
                  name: name.trim().isEmpty ? defaultName : name.trim(),
                )
              : SingBoxServerConfig.fromOutbound(
                  decoded,
                  id: id,
                  name: name.trim().isEmpty ? null : name.trim(),
                );
          await _singBox.addServerConfig(server);
          if (mounted) showAppSnack(context, 'پروفایل «${server.name}» اضافه شد');
        } else {
          final imported = await _singBox.importServerConfigs(trimmed);
          if (mounted) {
            showAppSnack(
              context,
              imported.isEmpty
                  ? 'کانفیگ پشتیبانی‌شده‌ای پیدا نشد'
                  : '${imported.length} سرور اضافه شد',
              error: imported.isEmpty,
            );
          }
        }
      } else {
        final imported = await _singBox.importServerConfigs(trimmed);
        if (mounted) {
          showAppSnack(
            context,
            imported.isEmpty
                ? 'کانفیگ پشتیبانی‌شده‌ای پیدا نشد'
                : '${imported.length} سرور اضافه شد',
            error: imported.isEmpty,
          );
        }
      }
      await _selectFirstIfNone();
    } on FormatException catch (e) {
      if (mounted) showAppSnack(context, 'فرمت کانفیگ درست نیست: ${e.message}', error: true);
    } on SingBoxException catch (e) {
      if (mounted) showAppSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showAppSnack(context, 'افزودن ناموفق بود: $e', error: true);
    } finally {
      _setWorking(false);
      await _mutated();
    }
  }

  Future<void> _importFromClipboard() async {
    if (_working) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (mounted) showAppSnack(context, 'کلیپ‌بورد خالی است.', error: true);
      return;
    }
    await _import(text);
  }

  Future<void> _importManually() async {
    if (_working) return;
    final text = await promptText(
      context,
      title: 'افزودن لینک، اشتراک یا JSON',
      hint: 'vless://…\nvmess://…\ntrojan://…\nss://…\nhttps://…/sub',
      helper: 'می‌توانی چند لینک را با خط جدید، کانفیگ Clash YAML، کانفیگ کامل sing-box یا آدرس اشتراک وارد کنی.',
      maxLines: 7,
      confirmLabel: 'افزودن',
    );
    if (text != null) await _import(text);
  }

  void _measureAll() {
    if (_pinging) return;
    if (widget.app.freeConfigs.syncing) {
      showAppSnack(context, 'اول صبر کن بروزرسانی کانفیگ‌های رایگان تمام شود.');
      return;
    }
    _pingSub?.cancel();
    _pingSub = null;
    if (_singBox.isConnected) {
      // While connected, proxy pings only work for the active server.
      showAppSnack(
        context,
        'برای پینگ همهٔ سرورها اول اتصال را قطع کن؛ الان فقط پینگ سرور فعال اندازه‌گیری می‌شود.',
      );
      final activeId = _activeId;
      if (activeId == null) {
        if (mounted) setState(() => _pinging = false);
        return;
      }
      setState(() => _pinging = true);
      _singBox
          .pingCurrentServer(method: SingBoxPingMethod.proxyHead)
          .then((r) {
            if (!mounted) return;
            setState(() {
              _pings[activeId] = r;
              _pinging = false;
            });
          })
          .catchError((Object e) {
            if (!mounted) return;
            setState(() {
              _pings[activeId] = SingBoxPingResult.failure(
                e.toString(),
                serverId: activeId,
              );
              _pinging = false;
            });
          });
      return;
    }
    final targets = _visibleServers();
    if (targets.isEmpty) {
      if (mounted) setState(() => _pinging = false);
      return;
    }
    setState(() {
      _pings.clear();
      _pinging = true;
    });
    _pingSub = _singBox
        .pingServers(
          targets,
          method: SingBoxPingMethod.proxyHead,
          concurrency: 6,
        )
        .listen(
          (r) {
            if (!mounted) return;
            setState(() {
              if (r.serverId != null) _pings[r.serverId!] = r;
            });
          },
          onDone: () {
            if (mounted) setState(() => _pinging = false);
          },
          onError: (_) {
            if (mounted) setState(() => _pinging = false);
          },
        );
  }

  Future<void> _select(String id) async {
    try {
      await _singBox.setActiveServerConfig(id);
      await _mutated();
    } catch (e) {
      if (mounted) showAppSnack(context, 'انتخاب سرور ناموفق بود: $e', error: true);
    }
  }

  Future<void> _connectNow(SingBoxServerConfig server) async {
    if (_connectingId != null) return;
    setState(() => _connectingId = server.id);
    // Stop a running free-config probe before starting the tunnel.
    widget.app.freeConfigs.cancelForConnection();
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
      if (mounted) showAppSnack(context, 'اتصال به «${server.name}» برقرار شد');
    } on SingBoxPermissionException {
      if (mounted) showAppSnack(context, 'دسترسی VPN داده نشد.', error: true);
    } on SingBoxException catch (e) {
      if (mounted) showAppSnack(context, friendlyError(e.message), error: true);
    } catch (e) {
      if (mounted) showAppSnack(context, friendlyError(e.toString()), error: true);
    } finally {
      if (mounted) setState(() => _connectingId = null);
      await _mutated();
    }
  }

  Future<void> _syncFree() async {
    final service = widget.app.freeConfigs;
    if (service.syncing) return;
    if (_pinging) {
      _pingSub?.cancel();
      _pingSub = null;
      if (mounted) setState(() => _pinging = false);
    }
    final outcome = await service.syncNow();
    if (!mounted || outcome.cancelled) return;
    showAppSnack(context, outcome.message, error: !outcome.success);
  }

  Future<void> _addTelegramChannel() async {
    final service = widget.app.freeConfigs;
    if (service.syncing) return;
    final input = await promptText(
      context,
      title: 'افزودن کانال عمومی تلگرام',
      hint: '@channel_username یا https://t.me/channel_username',
      helper:
          'فقط کانال‌های عمومی که آیدی @ دارند بدون ورود به حساب خوانده می‌شوند. برای کانال خصوصی، پست را از تلگرام به SV VPN اشتراک‌گذاری (Share) کن.',
      confirmLabel: 'افزودن',
    );
    if (input == null || !mounted) return;
    final error = await service.addTelegramChannel(input);
    if (!mounted) return;
    if (error != null) {
      showAppSnack(context, error, error: true);
      return;
    }
    showAppSnack(context, 'کانال اضافه شد؛ در حال دریافت کانفیگ‌ها…');
    await _syncFree();
  }

  Future<void> _removeTelegramChannel(String channel) async {
    final ok = await confirmAction(
      context,
      title: 'حذف کانال',
      message: 'کانال @$channel از فهرست دریافت کانفیگ‌ها حذف شود؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await widget.app.freeConfigs.removeTelegramChannel(channel);
    if (mounted) showAppSnack(context, 'کانال @$channel حذف شد.');
  }

  Future<void> _clearFree() async {
    final service = widget.app.freeConfigs;
    if (service.syncing) return;
    final ok = await confirmAction(
      context,
      title: 'حذف کانفیگ‌های رایگان',
      message:
          'همهٔ کانفیگ‌هایی که از منابع عمومی و تلگرامی ذخیره شده‌اند حذف شوند؟ کانفیگ‌ها و اشتراک‌های خودت دست نمی‌خورند.',
      confirmLabel: 'حذف رایگان‌ها',
      destructive: true,
    );
    if (!ok) return;
    await service.clear();
    if (mounted) showAppSnack(context, 'کانفیگ‌های رایگان حذف شدند.');
  }

  static int _freePingOf(SingBoxServerConfig server) {
    final match = RegExp(r'(\d+)\s*ms').firstMatch(server.name);
    return match == null ? 1 << 30 : int.tryParse(match.group(1)!) ?? (1 << 30);
  }

  Future<void> _connectFastestFree() async {
    final free = _servers.where(_isFree).toList();
    if (free.isEmpty) {
      showAppSnack(
        context,
        'هنوز کانفیگ رایگانی ذخیره نشده؛ اول بروزرسانی کن.',
        error: true,
      );
      return;
    }
    free.sort((a, b) => _freePingOf(a).compareTo(_freePingOf(b)));
    await _connectNow(free.first);
  }

  Future<void> _showDetails(SingBoxServerConfig server) async {
    String pretty;
    try {
      pretty = const JsonEncoder.withIndent('  ').convert(jsonDecode(server.config));
    } catch (_) {
      pretty = server.config;
    }
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(server.name),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (server.link != null && server.link!.isNotEmpty) ...[
                    const Text('لینک اتصال:', style: TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    SelectableText(
                      server.link!,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontSize: 11.5, height: 1.5),
                    ),
                    const SizedBox(height: 14),
                  ],
                  const Text('کانفیگ:', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  SelectableText(
                    pretty,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 11, height: 1.5),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (server.link != null && server.link!.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: server.link!));
                  if (!mounted) return;
                  if (dialogContext.mounted) Navigator.pop(dialogContext);
                  showAppSnack(context, 'لینک کپی شد');
                },
                child: const Text('کپی لینک'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('بستن'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteServer(SingBoxServerConfig server) async {
    final ok = await confirmAction(
      context,
      title: 'حذف پروفایل',
      message: 'پروفایل «${server.name}» حذف شود؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok) return;
    try {
      await _singBox.removeServerConfig(server.id);
      await _mutated();
    } catch (e) {
      if (mounted) showAppSnack(context, 'حذف ناموفق بود: $e', error: true);
    }
  }

  Future<void> _deleteSubscription(SingBoxSubscription sub) async {
    final ok = await confirmAction(
      context,
      title: 'حذف اشتراک',
      message: 'اشتراک «${sub.name}» و سرورهای آن حذف شوند؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok) return;
    try {
      await _singBox.removeSubscription(sub.id);
      await _mutated();
    } catch (e) {
      if (mounted) showAppSnack(context, 'حذف ناموفق بود: $e', error: true);
    }
  }

  String _pingLabel(SingBoxServerConfig server) {
    final r = _pings[server.id];
    if (r == null) return '';
    return r.success ? '${r.ping} ms' : 'ناموفق';
  }

  @override
  Widget build(BuildContext context) {
    final freeCount = _servers.where(_isFree).length;
    final mineCount = _servers.length - freeCount;
    final filter = (_filter == _ServerFilter.free && freeCount == 0)
        ? _ServerFilter.all
        : _filter;
    final visible = switch (filter) {
      _ServerFilter.all => _servers,
      _ServerFilter.mine => _servers.where((s) => !_isFree(s)).toList(),
      _ServerFilter.free => _servers.where(_isFree).toList(),
    };
    final horizontal = EdgeInsets.symmetric(horizontal: 16);

    return PageBackground(
      child: RefreshIndicator(
        onRefresh: _reload,
        color: AppColors.primary,
        backgroundColor: AppColors.surface,
        child: RadioGroup<String>(
          groupValue: _activeId,
          onChanged: (id) async {
            if (id != null) await _select(id);
          },
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  MediaQuery.paddingOf(context).top + 10,
                  16,
                  0,
                ),
                sliver: SliverList.list(
                  children: [
                    PageHeader(
                      title: 'سرورها و کانفیگ‌ها',
                      subtitle: 'V2Ray، Outline، Argo، Mask، Mami و اشتراک‌ها',
                      trailing: IconButton(
                        tooltip: 'به‌روزرسانی همه اشتراک‌ها',
                        onPressed: _subscriptions.isEmpty || _working
                            ? null
                            : _updateAllSubscriptions,
                        icon: _working
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2.2),
                              )
                            : const Icon(Icons.sync_rounded),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _working ? null : _importFromClipboard,
                            icon: const Icon(Icons.content_paste_rounded, size: 19),
                            label: const Text('از کلیپ‌بورد'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _working ? null : _importManually,
                            icon: const Icon(Icons.add_link_rounded, size: 20),
                            label: const Text('لینک / اشتراک'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _FreeConfigsCard(
                      service: widget.app.freeConfigs,
                      freeCount: freeCount,
                      onSync: _syncFree,
                      onClear: _clearFree,
                      onConnectFastest: _connectFastestFree,
                    ),
                    const SizedBox(height: 12),
                    _TelegramChannelsCard(
                      service: widget.app.freeConfigs,
                      onAdd: _addTelegramChannel,
                      onRemove: _removeTelegramChannel,
                      onSync: _syncFree,
                    ),
                    const SizedBox(height: 16),
                    if (_subscriptions.isNotEmpty)
                      const SectionTitle('اشتراک‌ها'),
                  ],
                ),
              ),
              if (_subscriptions.isNotEmpty)
                SliverPadding(
                  padding: horizontal,
                  sliver: SliverList.separated(
                    itemCount: _subscriptions.length,
                    itemBuilder: (context, index) {
                      final sub = _subscriptions[index];
                      return _SubscriptionCard(
                        subscription: sub,
                        onUpdate: () => _updateSubscription(sub),
                        onDelete: () => _deleteSubscription(sub),
                      );
                    },
                    separatorBuilder: (context, index) => const SizedBox(height: 10),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(16, _subscriptions.isEmpty ? 0 : 10, 16, 0),
                sliver: SliverList.list(
                  children: [
                    SectionTitle(
                      'پروفایل‌ها',
                      subtitle: _servers.isEmpty
                          ? null
                          : 'روی هر پروفایل بزن تا به‌عنوان سرور فعال انتخاب شود.',
                      trailing: _servers.isEmpty
                          ? null
                          : TextButton.icon(
                              onPressed: _pinging ? null : _measureAll,
                              icon: _pinging
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Icon(Icons.network_ping_rounded, size: 17),
                              label: const Text('پینگ همه'),
                            ),
                    ),
                    if (freeCount > 0) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            Expanded(
                              child: _FilterChip(
                                label: 'همه (${_servers.length})',
                                selected: filter == _ServerFilter.all,
                                onTap: () => setState(() => _filter = _ServerFilter.all),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _FilterChip(
                                label: 'خودم ($mineCount)',
                                selected: filter == _ServerFilter.mine,
                                onTap: () => setState(() => _filter = _ServerFilter.mine),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _FilterChip(
                                label: 'رایگان ($freeCount)',
                                selected: filter == _ServerFilter.free,
                                onTap: () => setState(() => _filter = _ServerFilter.free),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (_servers.isEmpty)
                      EmptyState(
                        icon: Icons.dns_outlined,
                        title: 'هنوز سروری نداری',
                        message:
                            'لینک vless://، vmess://، trojan://، ss://، hysteria2://، tuic://، wireguard:// یا آدرس اشتراک را از کلیپ‌بورد اضافه کن؛ یا از کارت بالا کانفیگ‌های رایگان تلگرامی را بروزرسانی کن.',
                        action: FilledButton.icon(
                          onPressed: _importManually,
                          icon: const Icon(Icons.add_rounded),
                          label: const Text('افزودن اولین کانفیگ'),
                        ),
                      )
                    else if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 22),
                        child: Center(
                          child: Text(
                            'در این دسته کانفیگی نیست.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (visible.isNotEmpty)
                SliverPadding(
                  padding: horizontal,
                  sliver: SliverList.separated(
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final server = visible[index];
                      return _ServerCard(
                        server: server,
                        selected: server.id == _activeId,
                        pingLabel: _pingLabel(server),
                        connecting: _connectingId == server.id,
                        onTap: () => _showDetails(server),
                        onSelect: () => _select(server.id),
                        onConnect: () => _connectNow(server),
                        onDelete: () => _deleteServer(server),
                      );
                    },
                    separatorBuilder: (context, index) => const SizedBox(height: 10),
                  ),
                ),
              const SliverPadding(
                padding: EdgeInsets.fromLTRB(16, 16, 16, 32),
                sliver: SliverToBoxAdapter(child: _ProtocolNote()),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FreeConfigsCard extends StatelessWidget {
  const _FreeConfigsCard({
    required this.service,
    required this.freeCount,
    required this.onSync,
    required this.onClear,
    required this.onConnectFastest,
  });

  final FreeConfigsService service;
  final int freeCount;
  final VoidCallback onSync;
  final VoidCallback onClear;
  final VoidCallback onConnectFastest;

  static String _relativeTime(DateTime? date) {
    if (date == null) return 'هنوز بروزرسانی نشده';
    final diff = DateTime.now().difference(date);
    if (diff.isNegative || diff.inMinutes < 1) return 'همین حالا';
    if (diff.inMinutes < 60) return '${diff.inMinutes} دقیقه پیش';
    if (diff.inHours < 24) return '${diff.inHours} ساعت پیش';
    return formatDate(date);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final syncing = service.syncing;
        final summary = service.summary;
        final error = service.error;
        final statusParts = <String>[
          if (freeCount > 0) '$freeCount کانفیگ سالم',
          'آخرین بروزرسانی: ${_relativeTime(service.lastSync)}',
          if (summary != null) '${summary.sourcesOk} از ${summary.sourcesTotal} منبع',
        ];

        String? progressText;
        double? progressValue;
        if (syncing) {
          switch (service.phase) {
            case FreeSyncPhase.fetching:
              progressText =
                  'دریافت از منابع… ${service.sourcesDone} از ${service.sourcesTotal}';
              progressValue = service.sourcesTotal == 0
                  ? null
                  : service.sourcesDone / service.sourcesTotal;
            case FreeSyncPhase.testing:
              progressText =
                  'تست واقعی ${service.tested} از ${service.total} • ${service.working} سالم';
              progressValue = service.total == 0
                  ? null
                  : service.tested / service.total;
            case FreeSyncPhase.saving:
              progressText = 'ذخیرهٔ کانفیگ‌های سالم…';
            case FreeSyncPhase.idle:
              break;
          }
        }

        return AppCard(
          borderColor: AppColors.cyan.withValues(alpha: 0.28),
          color: AppColors.cyan.withValues(alpha: 0.035),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.cyan.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.cloud_download_rounded,
                      color: AppColors.cyan,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'کانفیگ‌های رایگان تلگرامی',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Vazirmatn',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const InfoBadge(
                              label: 'روزانه',
                              color: AppColors.primary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'از منابع عمومی کانال‌های تلگرامی دریافت و با تست واقعی HTTP فقط سالم‌ها نگه داشته می‌شوند.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                statusParts.join(' • '),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11.5,
                  color: AppColors.muted,
                ),
              ),
              if (syncing) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: LinearProgressIndicator(
                    value: progressValue,
                    minHeight: 5,
                    backgroundColor: AppColors.border,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  progressText ?? 'در حال بروزرسانی…',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: AppColors.cyan,
                  ),
                ),
              ],
              if (!syncing && error != null && error.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  error,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: AppColors.danger,
                    height: 1.6,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    onPressed: syncing ? null : onSync,
                    icon: syncing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(syncing ? 'در حال بروزرسانی…' : 'بروزرسانی الان'),
                  ),
                  OutlinedButton.icon(
                    onPressed: syncing || freeCount == 0 ? null : onConnectFastest,
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: const Text('اتصال به سریع‌ترین'),
                  ),
                  if (freeCount > 0)
                    TextButton.icon(
                      onPressed: syncing ? null : onClear,
                      style: TextButton.styleFrom(foregroundColor: AppColors.danger),
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: const Text('حذف رایگان‌ها'),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Switch(
                    value: service.autoEnabled,
                    onChanged: syncing
                        ? null
                        : (value) => service.setAutoEnabled(value),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'بروزرسانی خودکار روزانه (هنگام باز کردن برنامه)',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.07),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.warning.withValues(alpha: 0.22),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.warning,
                      size: 17,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'این کانفیگ‌ها عمومی و ناشناس‌اند؛ ممکن است ناپایدار باشند یا ترافیک را ثبت کنند. برای کارهای حساس استفاده نکن. کانال‌های تلگرامی در ایران بدون VPN باز نمی‌شوند؛ برنامه علاوه بر خود تلگرام، از آینهٔ RSS و آینه‌های گیت‌هاب هم استفاده می‌کند، ولی اگر دریافت ناموفق بود پست را از تلگرام به SV VPN Share کن.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          height: 1.7,
                        ),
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

class _TelegramChannelsCard extends StatelessWidget {
  const _TelegramChannelsCard({
    required this.service,
    required this.onAdd,
    required this.onRemove,
    required this.onSync,
  });

  final FreeConfigsService service;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;
  final VoidCallback onSync;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final channels = service.telegramChannels;
        final failed = service.failedTelegramChannels;
        final syncing = service.syncing;
        return AppCard(
          borderColor: AppColors.primary.withValues(alpha: 0.24),
          color: AppColors.primary.withValues(alpha: 0.025),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.send_rounded,
                      color: AppColors.primary,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Flexible(
                              child: Text(
                                'کانال‌های تلگرام من',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Vazirmatn',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const InfoBadge(
                              label: 'عمومی',
                              color: AppColors.primary,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'آیدی کانال‌های عمومی تلگرام را اضافه کن تا همراه بروزرسانی، پست‌های اخیرشان خوانده و کانفیگ‌هایشان استخراج و تست شود.',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontSize: 11,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'کانال‌های پیش‌فرض: ${FreeConfigsService.builtinTelegramChannels.map((c) => '@$c').join('، ')}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              if (channels.isEmpty)
                Text(
                  'هنوز کانال شخصی اضافه نکرده‌ای.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                  ),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final channel in channels)
                      InputChip(
                        label: Text(
                          '@$channel',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        visualDensity: VisualDensity.compact,
                        onDeleted: syncing ? null : () => onRemove(channel),
                        deleteIcon: const Icon(Icons.close_rounded, size: 16),
                        deleteButtonTooltipMessage: 'حذف کانال',
                      ),
                  ],
                ),
              if (failed.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'دریافت از این کانال‌ها ناموفق بود: ${failed.map((c) => '@$c').join('، ')}. ممکن است در شبکهٔ فعلی فیلتر باشند؛ پست‌ها را با Share اضافه کن.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11.5,
                    color: AppColors.danger,
                    height: 1.6,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: syncing ? null : onAdd,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('افزودن کانال'),
                  ),
                  TextButton.icon(
                    onPressed: syncing ? null : onSync,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('بروزرسانی کانال‌ها'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.accent.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.accent.withValues(alpha: 0.2),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.ios_share_rounded,
                      color: AppColors.accent,
                      size: 17,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'برای کانال‌های خصوصی یا وقتی تلگرام فیلتر است: در تلگرام روی پست موردنظر «Share» بزن و «SV VPN» را انتخاب کن؛ کانفیگ‌ها و لینک‌های اشتراکش مستقیم وارد برنامه می‌شوند.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          height: 1.7,
                        ),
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

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.5)
                  : AppColors.border,
            ),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Vazirmatn',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: selected ? AppColors.primary : AppColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({
    required this.subscription,
    required this.onUpdate,
    required this.onDelete,
  });

  final SingBoxSubscription subscription;
  final VoidCallback onUpdate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final parts = <String>['${subscription.serverCount} سرور'];
    final used = subscription.used;
    final total = subscription.total;
    if (used != null) {
      parts.add(
        total != null && total > 0
            ? '${formatBytes(used)} از ${formatBytes(total)}'
            : '${formatBytes(used)} مصرف شده',
      );
    }
    if (subscription.expire != null) {
      parts.add(
        subscription.isExpired
            ? 'منقضی شده'
            : 'تا ${formatDate(subscription.expire)}',
      );
    }
    if (subscription.lastError != null) {
      parts.add('خطا: ${subscription.lastError}');
    }
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.cyan.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.rss_feed_rounded, color: AppColors.cyan, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  subscription.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  parts.join(' • '),
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (action) {
              if (action == 'update') onUpdate();
              if (action == 'delete') onDelete();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'update', child: Text('به‌روزرسانی')),
              PopupMenuItem(value: 'delete', child: Text('حذف اشتراک')),
            ],
          ),
        ],
      ),
    );
  }
}

class _ServerCard extends StatelessWidget {
  const _ServerCard({
    required this.server,
    required this.selected,
    required this.pingLabel,
    required this.connecting,
    required this.onTap,
    required this.onSelect,
    required this.onConnect,
    required this.onDelete,
  });

  final SingBoxServerConfig server;
  final bool selected;
  final String pingLabel;
  final bool connecting;
  final VoidCallback onTap;
  final VoidCallback onSelect;
  final VoidCallback onConnect;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final failed = pingLabel == 'ناموفق';
    return AppCard(
      onTap: onTap,
      borderColor: selected
          ? AppColors.primary.withValues(alpha: 0.55)
          : AppColors.border,
      color: selected
          ? AppColors.primary.withValues(alpha: 0.06)
          : AppColors.surface,
      padding: const EdgeInsets.fromLTRB(6, 10, 12, 10),
      child: Row(
        children: [
          Radio<String>(
            value: server.id,
            activeColor: AppColors.primary,
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSelect,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          server.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      InfoBadge(
                        label: protocolLabel(server.protocol),
                        color: AppColors.cyan,
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    '${server.server}:${server.port}',
                    textDirection: TextDirection.ltr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 11.5,
                      letterSpacing: 0.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (pingLabel.isNotEmpty) ...[
            const SizedBox(width: 6),
            InfoBadge(
              label: pingLabel,
              color: failed ? AppColors.danger : AppColors.primary,
            ),
          ],
          if (connecting)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded, size: 21),
              onSelected: (action) {
                if (action == 'connect') onConnect();
                if (action == 'delete') onDelete();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'connect', child: Text('اتصال فوری')),
                PopupMenuItem(value: 'delete', child: Text('حذف پروفایل')),
              ],
            ),
        ],
      ),
    );
  }
}

class _ProtocolNote extends StatelessWidget {
  const _ProtocolNote();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.accent.withValues(alpha: 0.05),
      borderColor: AppColors.accent.withValues(alpha: 0.18),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.hub_outlined, color: AppColors.accent, size: 19),
              const SizedBox(width: 8),
              Text(
                'پروتکل‌های پشتیبانی‌شده',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 13.5),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'VLESS (Reality، Vision، XHTTP)، VMess، Trojan، Shadowsocks (کلید Outline هم ss:// است)، Hysteria2، Hysteria، TUIC، WireGuard و AmneziaWG، AnyTLS، SOCKS و HTTP. اشتراک‌ها می‌توانند لینک ساده، Base64، Clash/Mihomo YAML، sing-box JSON یا SIP008 باشند. کانفیگ‌های Argo، Mask و Mami که VLESS/VMess هستند هم از همین‌جا وارد می‌شوند.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.8),
          ),
        ],
      ),
    );
  }
}
