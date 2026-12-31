import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:sing_box/sing_box.dart';

import '../app_state.dart';
import '../services/native_bridge.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/screen_header.dart';

/// Smart routing + per-app split tunnelling + DNS + backup/restore, built on
/// the real `sing_box` `SingBoxRoutingRules` API. Rules are applied on top of
/// every sing-box connection (and re-applied live while connected).
class RoutingSettingsScreen extends StatefulWidget {
  const RoutingSettingsScreen({super.key, required this.app});

  final AppState app;

  @override
  State<RoutingSettingsScreen> createState() => _RoutingSettingsScreenState();
}

class _AppEntry {
  const _AppEntry(this.package, this.label);

  final String package;
  final String label;
}

class _RoutingSettingsScreenState extends State<RoutingSettingsScreen> {
  final _singBox = SingBox.instance;

  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  SingBoxRoutingRules _rules = const SingBoxRoutingRules();

  List<_AppEntry> _apps = const [];
  bool _appsLoading = true;

  final _dns = TextEditingController();
  final _bypassDomains = TextEditingController();
  final _proxyDomains = TextEditingController();
  final _blockedDomains = TextEditingController();
  final _bypassSubnets = TextEditingController();
  final _proxySubnets = TextEditingController();

  static const _ownPackage = 'com.takwan.takvpn';

  @override
  void initState() {
    super.initState();
    _load();
    _loadApps();
  }

  @override
  void dispose() {
    _dns.dispose();
    _bypassDomains.dispose();
    _proxyDomains.dispose();
    _blockedDomains.dispose();
    _bypassSubnets.dispose();
    _proxySubnets.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final rules = await _singBox.getRoutingRules();
      if (!mounted) return;
      setState(() {
        _rules = rules;
        _fill(rules);
        _loading = false;
        _loadError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = e.toString();
      });
    }
  }

  void _fill(SingBoxRoutingRules rules) {
    _dns.text = rules.dnsServers.join('\n');
    _bypassDomains.text = rules.bypassDomains.join('\n');
    _proxyDomains.text = rules.proxyDomains.join('\n');
    _blockedDomains.text = rules.blockedDomains.join('\n');
    _bypassSubnets.text = rules.bypassSubnets.join('\n');
    _proxySubnets.text = rules.proxySubnets.join('\n');
  }

  Future<void> _loadApps() async {
    final raw = await NativeBridge.listApps();
    final seen = <String>{};
    final apps = <_AppEntry>[];
    for (final item in raw) {
      final pkg = (item['package'] ?? '').trim();
      if (pkg.isEmpty || pkg == _ownPackage || !seen.add(pkg)) continue;
      apps.add(_AppEntry(pkg, (item['label'] ?? pkg).trim()));
    }
    if (!mounted) return;
    setState(() {
      _apps = apps;
      _appsLoading = false;
    });
  }

  static List<String> _parseList(String text) {
    final out = <String>[];
    final seen = <String>{};
    for (final raw in text.split(RegExp(r'[\r\n,;]+'))) {
      final value = raw.trim();
      if (value.isEmpty || value.startsWith('#')) continue;
      final normalized = value.toLowerCase();
      if (seen.add(normalized)) out.add(value);
    }
    return out;
  }

  SingBoxRoutingRules _collect() {
    final rules = _rules.copyWith(
      dnsServers: _parseList(_dns.text),
      bypassDomains: _parseList(_bypassDomains.text),
      proxyDomains: _parseList(_proxyDomains.text),
      blockedDomains: _parseList(_blockedDomains.text),
      bypassSubnets: _parseList(_bypassSubnets.text),
      proxySubnets: _parseList(_proxySubnets.text),
    );
    return rules;
  }

  Future<void> _save() async {
    if (_saving) return;
    final next = _collect();
    setState(() => _saving = true);
    try {
      await _singBox.saveRoutingRules(next);
      if (!mounted) return;
      setState(() {
        _rules = next;
        _saving = false;
      });
      final embeddedActive = widget.app.embedded.isActive;
      showAppSnack(
        context,
        embeddedActive
            ? 'قوانین ذخیره شد. اتصال داخلی فعلی (WARP/Tor/…) قوانین را فقط هنگام اتصال بعدی اعمال می‌کند؛ برای اعمال فوری دوباره وصل شو.'
            : _singBox.status.isActive
                ? 'قوانین ذخیره و روی تونل فعال اعمال شد.'
                : 'قوانین ذخیره شد و در اتصال بعدی اعمال می‌شود.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppSnack(context, 'ذخیرهٔ قوانین ممکن نشد: $e', error: true);
    }
  }

  Future<void> _shareBackup() async {
    try {
      final routing = jsonDecode(await _singBox.exportRoutingRules());
      final payload = const JsonEncoder.withIndent('  ').convert({
        'sv_backup': 1,
        'routing': routing,
        'engine': jsonDecode(widget.app.engineOptions.exportJson()),
      });
      final shared = await NativeBridge.shareText(
        payload,
        subject: 'SV VPN backup',
      );
      if (!shared && mounted) {
        await _showJsonDialog(
          title: 'پشتیبان تنظیمات SV VPN',
          initial: payload,
          readOnly: true,
        );
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'ساخت پشتیبان ممکن نشد: $e', error: true);
      }
    }
  }

  Future<void> _importBackup() async {
    final text = await _showJsonDialog(
      title: 'بازگردانی پشتیبان',
      hint: 'JSON پشتیبان SV VPN یا JSON قوانین مسیریابی را اینجا بچسبان',
      confirmLabel: 'بازگردانی',
      readOnly: false,
    );
    if (text == null || text.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(text.trim());
      if (decoded is! Map) {
        throw const FormatException('JSON باید یک شیء باشد.');
      }
      final map = Map<String, dynamic>.from(decoded);
      if (map.containsKey('routing') && map['routing'] is Map) {
        final rules = await _singBox.importRoutingRules(
          jsonEncode(map['routing']),
        );
        if (map['engine'] is Map) {
          await widget.app.engineOptions.importJson(
            jsonEncode({'warp': (map['engine'] as Map)['warp'], 'tor': (map['engine'] as Map)['tor']}),
          );
        }
        if (!mounted) return;
        setState(() {
          _rules = rules;
          _fill(rules);
        });
        showAppSnack(
          context,
          'پشتیبان بازیابی شد: قوانین مسیریابی و تنظیمات موتورها.',
        );
      } else {
        final rules = await _singBox.importRoutingRules(text.trim());
        if (!mounted) return;
        setState(() {
          _rules = rules;
          _fill(rules);
        });
        showAppSnack(context, 'قوانین مسیریابی از JSON بازیابی شد.');
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'بازگردانی ممکن نشد: $e', error: true);
      }
    }
  }

  Future<String?> _showJsonDialog({
    required String title,
    String? hint,
    String initial = '',
    String confirmLabel = 'بستن',
    bool readOnly = true,
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: double.maxFinite,
            child: TextField(
              controller: controller,
              readOnly: readOnly,
              maxLines: 12,
              minLines: 6,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                height: 1.5,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: const TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 12,
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final data = controller.text;
                if (data.isNotEmpty) {
                  await NativeBridge.shareText(data, subject: title);
                }
              },
              child: const Text('اشتراک‌گذاری'),
            ),
            if (readOnly)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: Text(confirmLabel),
              )
            else ...[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('انصراف'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(controller.text),
                child: Text(confirmLabel),
              ),
            ],
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  Future<void> _pickApps({
    required String title,
    required List<String> selected,
    required ValueChanged<List<String>> onDone,
    String? note,
  }) async {
    if (_appsLoading) {
      showAppSnack(context, 'در حال خواندن برنامه‌های نصب‌شده…');
      return;
    }
    if (_apps.isEmpty) {
      showAppSnack(
        context,
        'هیچ برنامهٔ قابل‌اجرایی پیدا نشد؛ ممکن است اندروید فهرست برنامه‌ها را محدود کرده باشد.',
        error: true,
      );
      return;
    }
    final picked = selected.toSet();
    var query = '';
    final result = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final filtered = _apps
              .where((a) =>
                  query.isEmpty ||
                  a.label.toLowerCase().contains(query) ||
                  a.package.toLowerCase().contains(query))
              .toList(growable: false);
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Container(
              height: MediaQuery.sizeOf(context).height * 0.82,
              decoration: const BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
                border: Border.fromBorderSide(
                  BorderSide(color: AppColors.border),
                ),
              ),
              child: Column(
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
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          '${picked.length} انتخاب',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (note != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(note, style: Theme.of(context).textTheme.bodySmall),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: TextField(
                      onChanged: (v) =>
                          setSheetState(() => query = v.trim().toLowerCase()),
                      decoration: const InputDecoration(
                        hintText: 'جست‌وجوی برنامه…',
                        prefixIcon: Icon(Icons.search_rounded),
                      ),
                    ),
                  ),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Text(
                              'برنامه‌ای پیدا نشد.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          )
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final app = filtered[index];
                              final checked = picked.contains(app.package);
                              return CheckboxListTile(
                                value: checked,
                                onChanged: (v) => setSheetState(() {
                                  if (v == true) {
                                    picked.add(app.package);
                                  } else {
                                    picked.remove(app.package);
                                  }
                                }),
                                title: Text(
                                  app.label,
                                  style: const TextStyle(
                                    fontFamily: 'Vazirmatn',
                                    fontSize: 13.5,
                                  ),
                                ),
                                subtitle: Text(
                                  app.package,
                                  textDirection: TextDirection.ltr,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 10.5,
                                    color: AppColors.muted,
                                  ),
                                ),
                                secondary: CircleAvatar(
                                  backgroundColor: AppColors.surfaceHigh,
                                  child: Text(
                                    app.label.isEmpty
                                        ? '?'
                                        : String.fromCharCode(app.label.runes.first),
                                    style: const TextStyle(
                                      fontFamily: 'Vazirmatn',
                                      fontSize: 13,
                                      color: AppColors.onSurface,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      8,
                      16,
                      12 + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: Row(
                      children: [
                        TextButton(
                          onPressed: () => setSheetState(picked.clear),
                          child: const Text('پاک کردن'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.of(sheetContext).pop(
                              picked.toList(growable: false),
                            ),
                            child: const Text('ذخیرهٔ انتخاب'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (result != null) onDone(result);
  }

  String _appSummary(List<String> packages) {
    if (packages.isEmpty) return 'هیچ برنامه‌ای انتخاب نشده';
    final labels = <String>[];
    for (final pkg in packages.take(3)) {
      final match = _apps.where((a) => a.package == pkg).toList();
      labels.add(match.isNotEmpty ? match.first.label : pkg);
    }
    final extra = packages.length > 3 ? ' و ${packages.length - 3} برنامهٔ دیگر' : '';
    return '${labels.join('، ')}$extra';
  }

  Widget _card({
    required String title,
    String? subtitle,
    IconData? icon,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: AppColors.primary, size: 21),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: Theme.of(context).textTheme.titleMedium),
                      if (subtitle != null)
                        Text(
                          subtitle,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }

  Widget _switchRow(
    String title,
    String subtitle,
    bool value,
    ValueChanged<bool> onChanged,
  ) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        title,
        style: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
      value: value,
      onChanged: onChanged,
    );
  }

  Widget _multiField(
    TextEditingController controller,
    String label, {
    String? helper,
    int lines = 3,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        maxLines: lines,
        minLines: lines,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 3,
          alignLabelWithHint: true,
        ),
      ),
    );
  }

  Widget _appPickerRow({
    required String title,
    required String subtitle,
    required List<String> packages,
    required ValueChanged<List<String>> onChanged,
    String? note,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.surfaceHigh.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _pickApps(
            title: title,
            selected: packages,
            onDone: (value) => setState(() => onChanged(value)),
            note: note,
          ),
          child: Padding(
            padding: const EdgeInsets.all(13),
            child: Row(
              children: [
                Icon(
                  packages.isEmpty
                      ? Icons.apps_rounded
                      : Icons.check_circle_rounded,
                  color: packages.isEmpty ? AppColors.muted : AppColors.primary,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _appSummary(packages),
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 11.5,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.arrow_back_rounded,
                  size: 17,
                  color: AppColors.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final smartIran = _rules.bypassCountries.contains('ir');
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: PageBackground(
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _loadError != null
                  ? ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        SubScreenHeader(
                          title: 'مسیریابی هوشمند و تقسیم برنامه‌ها',
                          subtitle: 'تنظیمات واقعی sing-box',
                        ),
                        AppCard(
                          child: Column(
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: AppColors.danger,
                                size: 40,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'خواندن قوانین ممکن نشد: $_loadError',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: _load,
                                child: const Text('تلاش دوباره'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                      children: [
                        SubScreenHeader(
                          title: 'مسیریابی هوشمند و تقسیم برنامه‌ها',
                          subtitle: 'قوانین واقعی sing-box روی همهٔ اتصال‌ها',
                          trailing: IconButton(
                            tooltip: 'پشتیبان‌گیری',
                            onPressed: _shareBackup,
                            icon: const Icon(Icons.ios_share_rounded),
                          ),
                        ),
                        AppCard(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.hub_rounded,
                                color: AppColors.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'این قوانین روی همهٔ سرورهای sing-box (کانفیگ رایگان، اشتراک‌ها و سرورهای دستی) اعمال می‌شوند. برای WARP/Tor/Geph/URnetwork/Lantern داخلی فقط قاعده‌های DNS، مسدودسازی و تقسیم برنامه‌ها هنگام اتصال خوانده می‌شوند و تغییرات بعد از اتصال مجدد اعمال می‌شود.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _card(
                          title: 'حالت مسیریابی',
                          subtitle: 'چه ترافیکی از VPN عبور کند؟',
                          icon: Icons.alt_route_rounded,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OptionChip(
                                    label: 'همه‌چیز از VPN',
                                    selected: _rules.mode ==
                                        SingBoxRoutingMode.proxyAll,
                                    onTap: () => setState(
                                      () => _rules = _rules.copyWith(
                                        mode: SingBoxRoutingMode.proxyAll,
                                      ),
                                    ),
                                  ),
                                  OptionChip(
                                    label: 'فقط لیست پروکسی',
                                    selected: _rules.mode ==
                                        SingBoxRoutingMode.proxyListed,
                                    onTap: () => setState(
                                      () => _rules = _rules.copyWith(
                                        mode: SingBoxRoutingMode.proxyListed,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                _rules.mode == SingBoxRoutingMode.proxyAll
                                    ? 'حالت پیش‌فرض: تمام ترافیک از تونل می‌رود مگر چیزهایی که در لیست‌های دورزدن/مسدودسازی باشند.'
                                    : 'فقط دامنه‌ها و ساب‌نت‌های لیست پروکسی از تونل می‌روند؛ بقیه مستقیم وصل می‌شوند.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const Divider(height: 26),
                              _switchRow(
                                'مسیریابی هوشمند ایران',
                                'دامنه‌ها و IPهای ایران (قوانین geoip-ir و geosite-ir) مستقیم و بدون VPN باز می‌شوند و بقیه از تونل می‌روند. در حالت «همه‌چیز از VPN» معنا دارد.',
                                smartIran,
                                (v) {
                                  final set = _rules.bypassCountries.toSet();
                                  if (v) {
                                    set.add('ir');
                                  } else {
                                    set.remove('ir');
                                  }
                                  setState(
                                    () => _rules = _rules.copyWith(
                                      bypassCountries: set.toList()..sort(),
                                    ),
                                  );
                                },
                              ),
                              _switchRow(
                                'شبکهٔ محلی (LAN) مستقیم',
                                'آدرس‌های خصوصی و نام‌های محلی از تونل عبور نمی‌کنند.',
                                _rules.bypassLan,
                                (v) => setState(
                                  () => _rules = _rules.copyWith(bypassLan: v),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _card(
                          title: 'تقسیم برنامه‌ها (Per-App VPN)',
                          subtitle: 'کنترل کامل اینکه هر برنامه از VPN عبور کند',
                          icon: Icons.apps_rounded,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _appPickerRow(
                                title: 'برنامه‌هایی که از VPN خارج‌اند',
                                subtitle:
                                    'ترافیک این برنامه‌ها مستقیم از اینترنت خودت می‌رود (bypass). وقتی لیست «فقط از VPN» خالی باشد اعمال می‌شود.',
                                packages: _rules.bypassApps,
                                onChanged: (v) => _rules =
                                    _rules.copyWith(bypassApps: v),
                              ),
                              _appPickerRow(
                                title: 'فقط این برنامه‌ها از VPN بروند',
                                subtitle:
                                    'اگر چیزی انتخاب کنی، فقط همین برنامه‌ها وارد تونل می‌شوند و لیست دورزدن نادیده گرفته می‌شود (proxy/include).',
                                packages: _rules.proxyApps,
                                onChanged: (v) =>
                                    _rules = _rules.copyWith(proxyApps: v),
                                note:
                                    'سایر برنامه‌ها مستقیماً از اینترنت خودت استفاده می‌کنند و وارد VPN نمی‌شوند.',
                              ),
                              _appPickerRow(
                                title: 'برنامه‌های مسدود',
                                subtitle:
                                    'ترافیک این برنامه‌ها کاملاً رد می‌شود (reject)؛ نه VPN و نه اینترنت مستقیم.',
                                packages: _rules.blockedApps,
                                onChanged: (v) =>
                                    _rules = _rules.copyWith(blockedApps: v),
                              ),
                              if (_rules.proxyApps.isNotEmpty &&
                                  _rules.bypassApps.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'توجه: چون لیست «فقط از VPN» خالی نیست، انتخاب‌های «خارج از VPN» فعلاً نادیده گرفته می‌شوند.',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(color: AppColors.warning),
                                  ),
                                ),
                              if (_appsLoading)
                                const Padding(
                                  padding: EdgeInsets.only(top: 8),
                                  child: LinearProgressIndicator(minHeight: 2),
                                )
                              else
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    '${_apps.length} برنامهٔ قابل‌اجرا روی این دستگاه پیدا شد. برنامه‌ها از Android Launcher خوانده می‌شوند؛ SV VPN خودش هرگز در لیست‌ها قرار نمی‌گیرد.',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        _card(
                          title: 'DNS و IP',
                          subtitle: 'سرور DNS راه دور و نسخهٔ IP',
                          icon: Icons.dns_rounded,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _multiField(
                                _dns,
                                'سرورهای DNS راه دور (لیست)',
                                helper:
                                    'هر خط یک سرور: 1.1.1.1، tls://1.1.1.1، https://dns.google/dns-query، quic://… — اولین سرور پاسخ‌دهندهٔ اصلی است. خالی = پیش‌فرض (https://1.1.1.1/dns-query).',
                                lines: 2,
                              ),
                              Text(
                                'نسخهٔ IP',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  OptionChip(
                                    label: 'هر دو (dual)',
                                    selected:
                                        _rules.ipVersion == SingBoxIpVersion.dual,
                                    onTap: () => setState(
                                      () => _rules = _rules.copyWith(
                                        ipVersion: SingBoxIpVersion.dual,
                                      ),
                                    ),
                                  ),
                                  OptionChip(
                                    label: 'فقط IPv4',
                                    selected:
                                        _rules.ipVersion == SingBoxIpVersion.ipv4,
                                    onTap: () => setState(
                                      () => _rules = _rules.copyWith(
                                        ipVersion: SingBoxIpVersion.ipv4,
                                      ),
                                    ),
                                  ),
                                  OptionChip(
                                    label: 'فقط IPv6',
                                    selected:
                                        _rules.ipVersion == SingBoxIpVersion.ipv6,
                                    onTap: () => setState(
                                      () => _rules = _rules.copyWith(
                                        ipVersion: SingBoxIpVersion.ipv6,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        _card(
                          title: 'مسدودسازی و فیلترها',
                          subtitle: 'تبلیغات، QUIC و BitTorrent',
                          icon: Icons.block_rounded,
                          child: Column(
                            children: [
                              _switchRow(
                                'مسدودسازی تبلیغات',
                                'دامنه‌های تبلیغاتی شناخته‌شده (geosite-category-ads-all) رد می‌شوند.',
                                _rules.blockAds,
                                (v) => setState(
                                  () => _rules = _rules.copyWith(blockAds: v),
                                ),
                              ),
                              _switchRow(
                                'مسدودسازی QUIC (HTTP/3)',
                                'UDP/443 رد می‌شود تا مرورگرها سریع‌تر روی TCP/HTTP/2 بروند؛ برای پروکسی‌هایی که UDP را خوب حمل نمی‌کنند مفید است.',
                                _rules.blockQuic,
                                (v) => setState(
                                  () => _rules = _rules.copyWith(blockQuic: v),
                                ),
                              ),
                              _switchRow(
                                'BitTorrent مستقیم',
                                'ترافیک BitTorrent هرگز از VPN عبور نمی‌کند (نیازمند sniff فعال است؛ به‌صورت پیش‌فرض فعال است).',
                                _rules.bittorrentDirect,
                                (v) => setState(
                                  () => _rules = _rules.copyWith(
                                    bittorrentDirect: v,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _card(
                          title: 'لیست‌های دامنه و ساب‌نت',
                          subtitle: 'هر خط یا کاما یک ورودی؛ # برای توضیح',
                          icon: Icons.list_alt_rounded,
                          child: Column(
                            children: [
                              _multiField(
                                _bypassDomains,
                                'دامنه‌های مستقیم (bypass)',
                                helper: 'مثال: example.ir — پسوندها هم پوشش داده می‌شوند.',
                                lines: 2,
                              ),
                              _multiField(
                                _proxyDomains,
                                'دامنه‌های پروکسی (proxy)',
                                helper:
                                    'در هر حالتی از VPN می‌روند، حتی اگر در لیست مستقیم باشند.',
                                lines: 2,
                              ),
                              _multiField(
                                _blockedDomains,
                                'دامنه‌های مسدود',
                                helper: 'NXDOMAIN و رد اتصال.',
                                lines: 2,
                              ),
                              _multiField(
                                _bypassSubnets,
                                'ساب‌نت‌های مستقیم (CIDR)',
                                helper: 'مثال: 10.0.0.0/8 یا 192.168.1.0/24',
                                lines: 2,
                              ),
                              _multiField(
                                _proxySubnets,
                                'ساب‌نت‌های پروکسی (CIDR)',
                                helper: 'مثال: 1.1.1.1/32',
                                lines: 2,
                              ),
                            ],
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _importBackup,
                                icon: const Icon(Icons.restore_rounded),
                                label: const Text('بازگردانی پشتیبان'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _saving ? null : _save,
                                icon: _saving
                                    ? const SizedBox(
                                        width: 17,
                                        height: 17,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                        ),
                                      )
                                    : const Icon(Icons.save_rounded),
                                label: const Text('ذخیره و اعمال'),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'قوانین با فرمت استاندارد sing-box ذخیره می‌شوند؛ برای قوانین کشور/تبلیغات، هسته ممکن است Rule-Setها را هنگام اتصال از اینترنت دریافت کند.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}
