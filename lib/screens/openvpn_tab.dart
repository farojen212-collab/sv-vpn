import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:openvpn_flutter/openvpn_flutter.dart';
import 'package:sing_box/sing_box.dart';

import '../app_state.dart';
import '../services/openvpn_controller.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

class OpenVpnTab extends StatefulWidget {
  const OpenVpnTab({super.key, required this.app});

  final AppState app;

  @override
  State<OpenVpnTab> createState() => _OpenVpnTabState();
}

class _OpenVpnTabState extends State<OpenVpnTab> {
  OpenVpnController get _ovpn => widget.app.openvpn;

  Future<void> _importFile() async {
    try {
      final file = await FilePicker.pickFile(dialogTitle: 'انتخاب فایل .ovpn');
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final content = utf8.decode(bytes, allowMalformed: true).trim();
      if (content.isEmpty) {
        if (mounted) showAppSnack(context, 'فایل خالی است.', error: true);
        return;
      }
      if (!content.contains('remote ')) {
        if (mounted) {
          showAppSnack(context, 'این فایل شبیه کانفیگ .ovpn معتبر نیست.', error: true);
        }
        return;
      }
      final name = file.name.replaceFirst(RegExp(r'\.ovpn$', caseSensitive: false), '');
      if (!mounted) return;
      final profile = await showDialog<OvpnProfile>(
        context: context,
        builder: (_) => _ProfileDialog(config: content, initialName: name),
      );
      if (profile != null) {
        await _ovpn.addProfile(profile);
        if (mounted) showAppSnack(context, 'پروفایل «${profile.name}» ذخیره شد');
      }
    } catch (e) {
      if (mounted) showAppSnack(context, 'خواندن فایل ناموفق بود: $e', error: true);
    }
  }

  Future<void> _pasteConfig() async {
    final text = await promptText(
      context,
      title: 'چسباندن کانفیگ OpenVPN',
      hint: 'client\ndev tun\nproto udp\nremote vpn.example.com 1194\n…',
      helper: 'محتوای کامل فایل .ovpn را اینجا بچسبان.',
      maxLines: 7,
    );
    if (text == null || text.trim().isEmpty) return;
    if (!text.contains('remote ')) {
      if (mounted) {
        showAppSnack(context, 'کانفیگ باید حداقل یک خط remote داشته باشد.', error: true);
      }
      return;
    }
    if (!mounted) return;
    final profile = await showDialog<OvpnProfile>(
      context: context,
      builder: (_) => _ProfileDialog(config: text.trim(), initialName: 'OpenVPN'),
    );
    if (profile != null) {
      await _ovpn.addProfile(profile);
      if (mounted) showAppSnack(context, 'پروفایل «${profile.name}» ذخیره شد');
    }
  }

  Future<void> _connect(OvpnProfile profile) async {
    if (widget.app.embedded.isActive) {
      try {
        await widget.app.embedded.stopForOtherMode();
      } catch (_) {}
    }
    if (SingBox.instance.status.isActive) {
      try {
        await SingBox.instance.disconnect();
      } catch (_) {}
    }
    await _ovpn.connectProfile(profile);
  }

  Future<void> _toggleProfile(OvpnProfile profile) async {
    if (_ovpn.isConnected && _ovpn.activeProfileId == profile.id) {
      await _ovpn.disconnect();
    } else if (_ovpn.isConnecting && _ovpn.activeProfileId == profile.id) {
      await _ovpn.disconnect();
    } else {
      await _connect(profile);
    }
  }

  Future<void> _remove(OvpnProfile profile) async {
    final ok = await confirmAction(
      context,
      title: 'حذف پروفایل OpenVPN',
      message: 'پروفایل «${profile.name}» حذف شود؟',
      confirmLabel: 'حذف',
      destructive: true,
    );
    if (!ok) return;
    await _ovpn.removeProfile(profile.id);
  }

  void _showLogs() {
    _ovpn.refreshLogs();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (context) => Directionality(
        textDirection: TextDirection.rtl,
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.72,
          child: AnimatedBuilder(
            animation: _ovpn,
            builder: (context, _) {
              final logs = _ovpn.logs.reversed.toList();
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
                    child: Row(
                      children: [
                        const Icon(Icons.terminal_rounded, color: AppColors.primary, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'گزارش OpenVPN',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: 'بستن',
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  const Divider(),
                  Expanded(
                    child: logs.isEmpty
                        ? const Center(
                            child: Text(
                              'هنوز گزارشی ثبت نشده است.',
                              style: TextStyle(color: AppColors.muted),
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(12),
                            itemCount: logs.length,
                            itemBuilder: (context, index) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: SelectableText(
                                logs[index],
                                textDirection: TextDirection.ltr,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  height: 1.5,
                                  color: Color(0xFFCBD5E1),
                                ),
                              ),
                            ),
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

  String _stageLabel(VPNStage s) => switch (s) {
    VPNStage.prepare => 'در انتظار مجوز VPN…',
    VPNStage.vpn_generate_config => 'ساخت کانفیگ…',
    VPNStage.resolve => 'پیدا کردن آدرس سرور…',
    VPNStage.tcp_connect => 'برقراری ارتباط…',
    VPNStage.wait_connection => 'انتظار برای پاسخ سرور…',
    VPNStage.authenticating || VPNStage.authentication => 'احراز هویت…',
    VPNStage.get_config => 'دریافت تنظیمات از سرور…',
    VPNStage.assign_ip => 'اختصاص آدرس IP…',
    VPNStage.add_routes => 'افزودن مسیرها…',
    VPNStage.connecting => 'در حال اتصال…',
    VPNStage.reconnect => 'اتصال مجدد…',
    VPNStage.connected => 'اتصال برقرار است',
    VPNStage.disconnecting || VPNStage.exiting => 'در حال قطع اتصال…',
    VPNStage.disconnected => 'قطع',
    VPNStage.denied => 'مجوز VPN رد شد',
    VPNStage.auth_failed => 'نام کاربری یا رمز اشتباه است',
    VPNStage.error => 'خطا در اتصال',
    VPNStage.no_network => 'اینترنت در دسترس نیست',
    VPNStage.paused => 'موقتاً متوقف شده',
    VPNStage.auth_pending => 'نیاز به احراز هویت بیشتر',
    _ => 'در حال پردازش…',
  };

  @override
  Widget build(BuildContext context) {
    return PageBackground(
      child: AnimatedBuilder(
        animation: _ovpn,
        builder: (context, _) {
          final active = _ovpn.isActive;
          final profiles = _ovpn.profiles;
          return ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              MediaQuery.paddingOf(context).top + 10,
              16,
              32,
            ),
            children: [
              PageHeader(
                title: 'OpenVPN',
                subtitle: 'اتصال با فایل .ovpn و هسته واقعی OpenVPN',
                trailing: IconButton(
                  tooltip: 'گزارشها',
                  onPressed: _showLogs,
                  icon: const Icon(Icons.terminal_rounded),
                ),
              ),
              if (active || _ovpn.error != null) ...[
                _StatusCard(
                  controller: _ovpn,
                  stageLabel: _stageLabel(_ovpn.stage),
                  onDisconnect: _ovpn.disconnect,
                  onLogs: _showLogs,
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _importFile,
                      icon: const Icon(Icons.file_open_rounded, size: 19),
                      label: const Text('فایل .ovpn'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pasteConfig,
                      icon: const Icon(Icons.content_paste_rounded, size: 18),
                      label: const Text('چسباندن کانفیگ'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              SectionTitle(
                'پروفایلهای ذخیرهشده',
                subtitle: profiles.isEmpty
                    ? null
                    : '${profiles.length} پروفایل روی همین دستگاه ذخیره شده است.',
              ),
              if (profiles.isEmpty)
                EmptyState(
                  icon: Icons.vpn_key_outlined,
                  title: 'پروفایل OpenVPN نداری',
                  message:
                      'فایل .ovpn (مثلاً از سرور خودت یا سرویسدهندهات) را اضافه کن. نام کاربری، رمز و رمز کلید خصوصی اختیاری هستند.',
                  action: FilledButton.icon(
                    onPressed: _importFile,
                    icon: const Icon(Icons.file_open_rounded, size: 18),
                    label: const Text('انتخاب فایل .ovpn'),
                  ),
                )
              else
                for (final p in profiles) ...[
                  _ProfileCard(
                    profile: p,
                    stage: _ovpn.stage,
                    isActiveProfile: _ovpn.activeProfileId == p.id,
                    isConnecting:
                        _ovpn.isConnecting && _ovpn.activeProfileId == p.id,
                    isConnected: _ovpn.isConnected && _ovpn.activeProfileId == p.id,
                    onToggle: () => _toggleProfile(p),
                    onDelete: () => _remove(p),
                  ),
                  const SizedBox(height: 10),
                ],
              const SizedBox(height: 12),
              const _OpenVpnNote(),
            ],
          );
        },
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.controller,
    required this.stageLabel,
    required this.onDisconnect,
    required this.onLogs,
  });

  final OpenVpnController controller;
  final String stageLabel;
  final VoidCallback onDisconnect;
  final VoidCallback onLogs;

  @override
  Widget build(BuildContext context) {
    final connected = controller.isConnected;
    final connecting = controller.isConnecting;
    final status = controller.status;
    final byteIn = int.tryParse(status.byteIn ?? '0') ?? 0;
    final byteOut = int.tryParse(status.byteOut ?? '0') ?? 0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: connected
              ? [const Color(0xFF1A1B46), const Color(0xFF0C1428)]
              : [const Color(0xFF141E36), const Color(0xFF0A1222)],
        ),
        border: Border.all(
          color: connected
              ? AppColors.accent.withValues(alpha: 0.55)
              : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppColors.accent.withValues(alpha: 0.14),
                  border: Border.all(color: AppColors.accent.withValues(alpha: 0.35)),
                ),
                child: connecting
                    ? const Padding(
                        padding: EdgeInsets.all(13),
                        child: CircularProgressIndicator(strokeWidth: 2.4),
                      )
                    : Icon(
                        connected ? Icons.lock_rounded : Icons.lock_open_rounded,
                        color: connected ? AppColors.accent : AppColors.muted,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stageLabel,
                      style: const TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      controller.activeProfile?.name ??
                          (controller.isConnecting ? 'در حال اتصال به سرور…' : 'OpenVPN'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (connected)
                Text(
                  status.duration ?? '00:00:00',
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
            ],
          ),
          if (connected) ...[
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _Stat(
                    label: 'دانلود',
                    value: formatSpeed(status.speedIn),
                    sub: formatBytes(byteIn),
                    color: AppColors.primary,
                  ),
                ),
                Expanded(
                  child: _Stat(
                    label: 'آپلود',
                    value: formatSpeed(status.speedOut),
                    sub: formatBytes(byteOut),
                    color: AppColors.accent,
                  ),
                ),
              ],
            ),
          ],
          if (controller.error != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
              ),
              child: SelectableText(
                friendlyError(controller.error!),
                style: const TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 12,
                  height: 1.6,
                  color: Color(0xFFFECACA),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              if (controller.isActive)
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onDisconnect,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.danger,
                      foregroundColor: const Color(0xFF2A0606),
                    ),
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('قطع اتصال'),
                  ),
                ),
              if (controller.isActive) const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onLogs,
                  icon: const Icon(Icons.terminal_rounded, size: 18),
                  label: const Text('گزارش زنده'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
  });

  final String label;
  final String value;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          textDirection: TextDirection.ltr,
          style: const TextStyle(
            fontFamily: 'Vazirmatn',
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          sub,
          textDirection: TextDirection.ltr,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
        ),
      ],
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.stage,
    required this.isActiveProfile,
    required this.isConnecting,
    required this.isConnected,
    required this.onToggle,
    required this.onDelete,
  });

  final OvpnProfile profile;
  final VPNStage stage;
  final bool isActiveProfile;
  final bool isConnecting;
  final bool isConnected;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final highlight = isActiveProfile && (isConnected || isConnecting);
    return AppCard(
      borderColor: highlight
          ? AppColors.accent.withValues(alpha: 0.5)
          : AppColors.border,
      color: highlight
          ? AppColors.accent.withValues(alpha: 0.07)
          : AppColors.surface,
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              isConnected ? Icons.lock_rounded : Icons.description_outlined,
              color: AppColors.accent,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.name,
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
                  [
                    if (profile.username.trim().isNotEmpty)
                      'کاربر: ${profile.username.trim()}',
                    if (profile.privateKeyPassword.isNotEmpty)
                      'کلید خصوصی رمزدار',
                    'فایل .ovpn',
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ],
            ),
          ),
          if (highlight) ...[
            const SizedBox(width: 6),
            InfoBadge(
              label: isConnected ? 'متصل' : 'در حال اتصال',
              color: isConnected ? AppColors.primary : AppColors.warning,
            ),
          ],
          IconButton(
            tooltip: isConnected || isConnecting ? 'قطع اتصال' : 'اتصال',
            onPressed: onToggle,
            icon: Icon(
              isConnected || isConnecting
                  ? Icons.stop_circle_outlined
                  : Icons.play_circle_fill_rounded,
              color: isConnected || isConnecting
                  ? AppColors.danger
                  : AppColors.primary,
              size: 30,
            ),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, size: 21),
            onSelected: (action) {
              if (action == 'delete') onDelete();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'delete', child: Text('حذف پروفایل')),
            ],
          ),
        ],
      ),
    );
  }
}

class _OpenVpnNote extends StatelessWidget {
  const _OpenVpnNote();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.accent.withValues(alpha: 0.05),
      borderColor: AppColors.accent.withValues(alpha: 0.18),
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded, color: AppColors.accent, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'اندروید در هر لحظه فقط یک VPN فعال را نگه میدارد؛ با اتصال OpenVPN، اتصال sing-box یا VPN دیگری قطع میشود. پروفایلها و رمزها فقط روی همین دستگاه ذخیره میشوند.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileDialog extends StatefulWidget {
  const _ProfileDialog({required this.config, required this.initialName});

  final String config;
  final String initialName;

  @override
  State<_ProfileDialog> createState() => _ProfileDialogState();
}

class _ProfileDialogState extends State<_ProfileDialog> {
  late final TextEditingController _name;
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _keyPassword = TextEditingController();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    _keyPassword.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('مشخصات پروفایل OpenVPN'),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: 'نام پروفایل',
                    hintText: 'مثلاً سرور آلمان',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _username,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'نام کاربری (اختیاری)',
                    hintText: 'auth-user-pass',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _password,
                  obscureText: _obscure,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رمز عبور (اختیاری)',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _keyPassword,
                  obscureText: _obscure,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'رمز کلید خصوصی (اختیاری)',
                    helperText: 'فقط اگر کلید <key> در فایل رمزگذاری شده است.',
                    helperMaxLines: 2,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Checkbox(
                      value: !_obscure,
                      onChanged: (v) => setState(() => _obscure = !(v ?? false)),
                    ),
                    const Expanded(child: Text('نمایش رمزها')),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () {
              final name = _name.text.trim();
              Navigator.pop(
                context,
                OvpnProfile(
                  id: 'ovpn-${DateTime.now().microsecondsSinceEpoch}',
                  name: name.isEmpty ? 'OpenVPN' : name,
                  config: widget.config,
                  username: _username.text.trim(),
                  password: _password.text,
                  privateKeyPassword: _keyPassword.text,
                ),
              );
            },
            child: const Text('ذخیره پروفایل'),
          ),
        ],
      ),
    );
  }
}
