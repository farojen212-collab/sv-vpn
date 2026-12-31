import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sing_box/sing_box.dart';

import '../app_info.dart';
import '../app_state.dart';
import '../services/embedded_cores_service.dart';
import '../services/native_bridge.dart';
import '../services/update_service.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'doctor_screen.dart';
import 'engine_catalog_screen.dart';
import 'engine_settings_screen.dart';
import 'game_booster_screen.dart';
import 'routing_settings_screen.dart';

class LogsTab extends StatefulWidget {
  const LogsTab({super.key, required this.app});

  final AppState app;

  @override
  State<LogsTab> createState() => _LogsTabState();
}

class _LogsTabState extends State<LogsTab> {
  final _singBox = SingBox.instance;
  final _singBoxLogs = SingBox.instance.watchLogBuffer(maxEntries: 1500);

  int _source = 0;
  SingBoxSettings? _settings;
  bool _loadingSettings = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    try {
      final s = await _singBox.getSettings();
      if (mounted) {
        setState(() {
          _settings = s;
          _loadingSettings = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingSettings = false);
    }
  }

  Future<void> _setSetting(String key, bool value) async {
    try {
      await _singBox.updateSetting(key, value);
    } catch (e) {
      if (mounted) showAppSnack(context, 'ذخیره تنظیم ناموفق بود: $e', error: true);
    }
    await _loadSettings();
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    );
  }

  Future<void> _openSystemVpnSettings() async {
    try {
      await _singBox.openVpnSettings();
    } catch (e) {
      if (mounted) showAppSnack(context, 'باز کردن تنظیمات ممکن نشد: $e', error: true);
    }
  }

  Future<void> _requestNotification() async {
    try {
      final granted = await _singBox.requestNotificationPermission();
      if (mounted) {
        showAppSnack(
          context,
          granted ? 'مجوز اعلان داده شد.' : 'مجوز اعلان داده نشد.',
          error: !granted,
        );
      }
    } catch (e) {
      if (mounted) showAppSnack(context, 'درخواست مجوز ناموفق بود: $e', error: true);
    }
  }

  Future<void> _addQuickTile() async {
    try {
      final result = await _singBox.requestAddQuickSettingsTile();
      if (!mounted) return;
      final message = switch (result) {
        SingBoxQuickTileResult.added => 'دکمه تنظیمات سریع اضافه شد.',
        SingBoxQuickTileResult.alreadyAdded => 'دکمه تنظیمات سریع از قبل اضافه شده است.',
        SingBoxQuickTileResult.declined => 'افزودن دکمه لغو شد.',
        SingBoxQuickTileResult.unsupported => 'این قابلیت روی این دستگاه پشتیبانی نمیشود.',
      };
      showAppSnack(context, message, error: result == SingBoxQuickTileResult.declined);
    } catch (e) {
      if (mounted) showAppSnack(context, 'افزودن دکمه ناموفق بود: $e', error: true);
    }
  }

  Future<void> _copyContact(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showAppSnack(context, '$label کپی شد.');
  }

  Future<void> _copyLogText(String text, String label) async {
    if (text.trim().isEmpty) {
      if (mounted) showAppSnack(context, 'گزارشی برای کپی وجود ندارد.', error: true);
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showAppSnack(context, 'گزارش $label کپی شد.');
  }

  Future<void> _shareLogText(String text, String label) async {
    if (text.trim().isEmpty) {
      if (mounted) showAppSnack(context, 'گزارشی برای اشتراک وجود ندارد.', error: true);
      return;
    }
    final ok = await NativeBridge.shareText(
      text,
      subject: 'SV VPN — گزارش $label',
    );
    if (!ok) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) {
        showAppSnack(
          context,
          'اشتراک‌گذاری ممکن نشد؛ گزارش در حافظه کپی شد.',
          error: true,
        );
      }
    }
  }

  Future<void> _openContactUrl(String url, String label) async {
    final ok = await NativeBridge.openUrl(url);
    if (!ok && mounted) {
      showAppSnack(
        context,
        'باز کردن $label ممکن نشد؛ میتوانی مقدار را کپی کنی.',
        error: true,
      );
    }
  }

  Color _logColor(BuildContext context, SingBoxLogLevel level) {
    if (level.isAtLeast(SingBoxLogLevel.error)) return AppColors.danger;
    if (level == SingBoxLogLevel.warn) return AppColors.warning;
    if (level == SingBoxLogLevel.debug || level == SingBoxLogLevel.trace) {
      return AppColors.muted;
    }
    return const Color(0xFFCBD5E1);
  }

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    return PageBackground(
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          16,
          MediaQuery.paddingOf(context).top + 10,
          16,
          32,
        ),
        children: [
          const PageHeader(
            title: 'تنظیمات و گزارشها',
            subtitle: 'گزارش زنده هستهها و تنظیمات VPN',
          ),
          const SectionTitle('تنظیمات اتصال'),
          AppCard(
            padding: EdgeInsets.zero,
            child: _loadingSettings || s == null
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : Column(
                    children: [
                      SwitchListTile(
                        value: s.autoConnectOnStart,
                        onChanged: (v) => _setSetting(
                          SingBoxSettings.keyAutoConnectOnStart,
                          v,
                        ),
                        title: const Text(
                          'اتصال خودکار در شروع برنامه',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'به آخرین سرور انتخابشده وصل شو',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        secondary: const Icon(Icons.play_circle_outline_rounded, color: AppColors.primary),
                      ),
                      const Divider(),
                      SwitchListTile(
                        value: s.startOnBoot,
                        onChanged: (v) =>
                            _setSetting(SingBoxSettings.keyStartOnBoot, v),
                        title: const Text(
                          'اتصال خودکار بعد از روشن شدن گوشی',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'نیازمند مجوز VPN و اتصال قبلی موفق',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        secondary: const Icon(Icons.restart_alt_rounded, color: AppColors.primary),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.security_rounded, color: AppColors.primary),
                        title: const Text(
                          'تنظیمات VPN سیستم',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'Always-on VPN و Block connections without VPN',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: _openSystemVpnSettings,
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.notifications_active_outlined, color: AppColors.primary),
                        title: const Text(
                          'مجوز اعلان',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'برای دیده شدن اعلان VPN در اندروید ۱۳ به بالا',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: _requestNotification,
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.widgets_outlined, color: AppColors.primary),
                        title: const Text(
                          'افزودن دکمه تنظیمات سریع',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'روشن/خاموش کردن VPN از پنل سریع اندروید',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: _addQuickTile,
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.alt_route_rounded, color: AppColors.primary),
                        title: const Text(
                          'مسیریابی هوشمند و تقسیم برنامه‌ها',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'قوانین sing-box، DNS، مسدودسازی و انتخاب برنامه‌ها',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () => _openScreen(
                          RoutingSettingsScreen(app: widget.app),
                        ),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.tune_rounded, color: AppColors.primary),
                        title: const Text(
                          'تنظیمات موتورهای داخلی',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'پروتکل/اسکن/ECH/Noize موتور Aether و کشور/پل‌های Tor',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () => _openScreen(
                          EngineSettingsScreen(
                            options: widget.app.engineOptions,
                          ),
                        ),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.health_and_safety_rounded, color: AppColors.primary),
                        title: const Text(
                          'دکتر کلودفلر و اسکن IP تمیز',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'تست واقعی DNS/TCP/TLS و اسکن TCP+TLS محدودهٔ IPv4',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () => _openScreen(const DoctorScreen()),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.sports_esports_rounded, color: AppColors.primary),
                        title: const Text(
                          'بوستر بازی و رقابت DNS',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'پینگ واقعی سرورهای بازی و رقابت DNSهای گیمینگ/بایپس',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () => _openScreen(
                          GameBoosterScreen(app: widget.app),
                        ),
                      ),
                      const Divider(),
                      ListTile(
                        leading: const Icon(Icons.inventory_2_rounded, color: AppColors.primary),
                        title: const Text(
                          'موتورها و قابلیت‌های MLM VPN',
                          style: TextStyle(fontFamily: 'Vazirmatn', fontSize: 13.5),
                        ),
                        subtitle: Text(
                          'فهرست صادقانهٔ موجود/نسبی/ناموجود با اعتبار mlmvpn',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        trailing: const Icon(Icons.chevron_left_rounded),
                        onTap: () => _openScreen(const EngineCatalogScreen()),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 20),
          SectionTitle(
            'گزارش زنده',
            trailing: _source == 0
                ? TextButton.icon(
                    onPressed: () => _singBox.clearLogs().catchError((_) {}),
                    icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                    label: const Text('پاک کردن'),
                  )
                : _source == 1
                    ? TextButton.icon(
                        onPressed: () => widget.app.openvpn.refreshLogs(),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('به‌روزرسانی'),
                      )
                    : TextButton.icon(
                        onPressed: () => widget.app.embedded.refreshLogs(),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text('به‌روزرسانی'),
                      ),
          ),
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _SourceChip(
                        label: 'sing-box',
                        icon: Icons.shield_outlined,
                        selected: _source == 0,
                        onTap: () => setState(() => _source = 0),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SourceChip(
                        label: 'OpenVPN',
                        icon: Icons.vpn_key_outlined,
                        selected: _source == 1,
                        onTap: () => setState(() => _source = 1),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SourceChip(
                        label: 'داخلی',
                        icon: Icons.public_rounded,
                        selected: _source == 2,
                        onTap: () => setState(() => _source = 2),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Divider(),
                SizedBox(
                  height: 380,
                  child: _source == 0
                      ? _buildSingBoxLogs(context)
                      : _source == 1
                          ? _buildOpenVpnLogs(context)
                          : _buildEmbeddedLogs(context),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SectionTitle('درباره SV VPN'),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: const LinearGradient(
                          colors: [AppColors.primary, AppColors.accent],
                        ),
                      ),
                      child: const Icon(
                        Icons.shield_rounded,
                        color: Colors.white,
                        size: 23,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'SV VPN',
                            style: TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'نسخه $kAppVersionName',
                            style: TextStyle(
                              fontFamily: 'Vazirmatn',
                              fontSize: 11.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'هسته‌ها: sing-box lx 1.14.6-lx.43 (با پشتیبانی XHTTP، AmneziaWG و VLESS encryption)، OpenVPN (ics-openvpn)، هسته‌های داخلی رایگان Aether v2.5.0 (WARP؛ شامل Tor/Arti و lyrebird)، psiphon-tunnel-core (سایفون توربو)، کتابخانهٔ رسمی و بدون تغییر Geph 5.9.5 (libgeph.so؛ عموماً MPL-2.0 و کتابخانه‌های سطح پایین ISC)، SDK رسمی URnetwork (MPL-2.0؛ پل و کد سازگار با اعتبار «Original developer: mlmvpn» از MLM VPN) و Lantern با هستهٔ Radiance (GPL-3.0)، و همچنین Orbot اختیاری.\n\nاین برنامه هیچ سرور رایگان یا کانفیگ جعلی داخلی ندارد؛ اتصال با هسته‌های داخلی WARP/سایفون توربو/Tor/Geph/URnetwork/Lantern، کانفیگ و اشتراک واقعی خودت، فایل .ovpn یا Orbot برقرار می‌شود. URnetwork در بار اول پس از پذیرش قوانین URnetwork حساب فوری می‌سازد و عبارت بازیابی را نمایش می‌دهد؛ Lantern حساب رایگان فوری را خود هسته می‌سازد. Geph فقط روی arm64-v8a و armeabi-v7a و URnetwork و Lantern فقط روی arm64-v8a هستند. کانفیگ‌های رایگان از منابع عمومی واقعی (از جمله Outline/Shadowmere، Amnezia WireGuard، Mahsa NG، OpenRay و کانال‌های تلگرامی) دریافت و با تست واقعی HTTP فیلتر می‌شوند و ممکن است ناپایدار یا ناشناس باشند.\n\nبه دلیل استفاده از هسته‌های GPL/AGPL (sing-box، OpenVPN، Aether، psiphon-tunnel-core، lyrebird، Radiance/Lantern) و Geph، توزیع این برنامه تحت GPL-3.0 است. متن مجوزها و اعلان‌های شخص ثالث در پوشهٔ licenses مخزن GitHub پروژه موجود است.\n\nرابط کاربری با الهام از MLM VPN بازطراحی شده است و برخی از تصاویر برنامه (آیکون‌های سایفون، رادار/Scout، Flux، Mae، Doctor و MLM AI) از مخزن GPL-3.0 آن برداشته شده‌اند — Original developer: mlmvpn (https://github.com/mlmvpn)',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.8),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.balance_rounded, color: AppColors.primary, size: 19),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'هسته‌های متن‌باز و مجوزها',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'هسته‌های داخلی از Aether v2.5.0 (AGPL-3.0؛ شامل Tor/Arti با مجوز BSD-3 و lyrebird با مجوز GPL-3.0)، psiphon-tunnel-core (GPL-3.0)، sing-box (GPL-3.0)، کتابخانهٔ رسمی Geph 5.9.5 (عموماً MPL-2.0؛ کتابخانه‌های سطح پایین ISC)، SDK رسمی URnetwork (MPL-2.0) و Lantern با هستهٔ Radiance (GPL-3.0) استفاده می‌کنند. پل‌های Kotlin/Go گف، URnetwork و Lantern، نردبان حامل‌های WARP و بخشی از تصاویر رابط کاربری با اقتباس از پروژهٔ GPL-3.0 MLM VPN ساخته شده‌اند — Original developer: mlmvpn — https://github.com/mlmvpn. متن کامل مجوزها و اعلان‌های شخص ثالث در پوشهٔ licenses مخزن پروژه قرار دارد و کد منبع همهٔ این هسته‌ها عمومی است.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.8),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _openContactUrl(kGithubRepoUrl, 'مخزن SV VPN'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('مخزن SV VPN'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openContactUrl(
                        'https://github.com/CluvexStudio/Aether/tree/v2.5.0',
                        'Aether',
                      ),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('Aether'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openContactUrl(
                        'https://github.com/Psiphon-Labs/psiphon-tunnel-core',
                        'psiphon-tunnel-core',
                      ),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('Psiphon core'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openContactUrl(
                        'https://github.com/geph-official/geph5',
                        'Geph 5',
                      ),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('Geph 5'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openContactUrl(
                        'https://github.com/urnetwork/sdk',
                        'URnetwork SDK',
                      ),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('URnetwork SDK'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openContactUrl(
                        'https://github.com/getlantern/radiance',
                        'Radiance (Lantern)',
                      ),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('Radiance / Lantern'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openContactUrl(kMlmVpnUrl, 'MLM VPN'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38)),
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('MLM VPN (mlmvpn)'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const SectionTitle('به‌روزرسانی برنامه'),
          ListenableBuilder(
            listenable: widget.app.updates,
            builder: (context, _) => _UpdateCard(updates: widget.app.updates),
          ),
          const SizedBox(height: 20),
          const SectionTitle('ارتباط با سازنده'),
          AppCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                _ContactRow(
                  icon: Icons.email_outlined,
                  label: 'ایمیل',
                  value: kContactEmail,
                  onCopy: () => _copyContact(kContactEmail, 'ایمیل'),
                  onOpen: () => _openContactUrl(
                    'mailto:$kContactEmail?subject=SV%20VPN',
                    'برنامهٔ ایمیل',
                  ),
                ),
                const Divider(),
                _ContactRow(
                  icon: Icons.send_rounded,
                  label: 'تلگرام',
                  value: '@$kTelegramUsername',
                  onCopy: () => _copyContact('@$kTelegramUsername', 'آیدی تلگرام'),
                  onOpen: () => _openContactUrl(kTelegramUrl, 'تلگرام'),
                ),
                const SizedBox(height: 6),
                Text(
                  'برای باز کردن تلگرام ممکن است به VPN نیاز داشته باشی؛ می‌توانی آیدی را کپی کنی.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(fontSize: 10.5, height: 1.6),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSingBoxLogs(BuildContext context) {
    return StreamBuilder<List<SingBoxLogEntry>>(
      stream: _singBoxLogs,
      builder: (context, snapshot) {
        final entries = (snapshot.data ?? const <SingBoxLogEntry>[])
            .reversed
            .toList();
        if (entries.isEmpty) {
          return const Center(
            child: Text(
              'گزارشی نیست. هنگام اتصال، گزارش هسته اینجا نمایش داده میشود.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 12,
                color: AppColors.muted,
              ),
            ),
          );
        }
        final export = entries.map((e) => e.plainMessage).join('\n');
        return Column(
          children: [
            _LogExportBar(
              onCopy: () => _copyLogText(export, 'sing-box'),
              onShare: () => _shareLogText(export, 'sing-box'),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: entries.length,
                itemBuilder: (context, index) {
                  final e = entries[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: SelectableText(
                      e.plainMessage,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        height: 1.5,
                        color: _logColor(context, e.level),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildOpenVpnLogs(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.app.openvpn,
      builder: (context, _) {
        final logs = widget.app.openvpn.logs.reversed.toList();
        if (logs.isEmpty) {
          return const Center(
            child: Text(
              'گزارشی نیست. هنگام اتصال OpenVPN، گزارش موتور اینجا نمایش داده میشود.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 12,
                color: AppColors.muted,
              ),
            ),
          );
        }
        final export = logs.join('\n');
        return Column(
          children: [
            _LogExportBar(
              onCopy: () => _copyLogText(export, 'OpenVPN'),
              onShare: () => _shareLogText(export, 'OpenVPN'),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: logs.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: SelectableText(
                    logs[index],
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      height: 1.5,
                      color: AppColors.mutedStrong,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildEmbeddedLogs(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.app.embedded,
      builder: (context, _) {
        final logs = widget.app.embedded.logs.reversed.toList();
        if (logs.isEmpty) {
          return const Center(
            child: Text(
              'گزارشی نیست. هنگام استفاده از WARP، سایفون توربو، Tor، Geph، URnetwork یا Lantern داخلی، گزارش هسته اینجا نمایش داده می‌شود.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 12,
                color: AppColors.muted,
              ),
            ),
          );
        }
        final export = logs.join('\n');
        return Column(
          children: [
            _LogExportBar(
              onCopy: () => _copyLogText(
                export,
                widget.app.embedded.kind?.shortName ?? 'هستهٔ داخلی',
              ),
              onShare: () => _shareLogText(
                export,
                widget.app.embedded.kind?.shortName ?? 'هستهٔ داخلی',
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: logs.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: SelectableText(
                    logs[index],
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      height: 1.5,
                      color: AppColors.mutedStrong,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Copy / share buttons shown above a live log list.
class _LogExportBar extends StatelessWidget {
  const _LogExportBar({required this.onCopy, required this.onShare});

  final VoidCallback onCopy;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        TextButton.icon(
          onPressed: onCopy,
          icon: const Icon(Icons.copy_rounded, size: 16),
          label: const Text('کپی گزارش'),
        ),
        TextButton.icon(
          onPressed: onShare,
          icon: const Icon(Icons.ios_share_rounded, size: 16),
          label: const Text('اشتراک‌گذاری'),
        ),
      ],
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? AppColors.primary.withValues(alpha: 0.14)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.5)
                  : AppColors.border,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 17,
                color: selected ? AppColors.primary : AppColors.muted,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? AppColors.primary : AppColors.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpdateCard extends StatelessWidget {
  const _UpdateCard({required this.updates});

  final UpdateService updates;

  Future<void> _openReleases(BuildContext context) async {
    final url = '$kGithubRepoUrl/releases/latest';
    final ok = await NativeBridge.openUrl(url);
    if (!ok && context.mounted) {
      showAppSnack(
        context,
        'باز کردن صفحهٔ انتشار ممکن نشد: $url',
        error: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = updates.availableUpdate;
    final checking = updates.isChecking;
    final downloading = updates.isDownloading;
    final installing = updates.isInstalling;
    final error = updates.error;
    final message = updates.message;
    final busy = checking || downloading || installing;
    final percent =
        updates.progress == null ? null : (updates.progress! * 100).round();
    final hasUpdate = info != null;
    final versionName = info?.versionName ?? '';
    final subtitle = downloading
        ? 'در حال دانلود نسخهٔ $versionName…'
        : installing
            ? 'در حال آماده‌سازی نصب…'
            : checking
                ? 'در حال بررسی نسخهٔ جدید…'
                : hasUpdate
                    ? 'نسخهٔ $versionName در دسترس است'
                    : 'بررسی خودکار هنگام باز شدن برنامه انجام می‌شود.';

    return AppCard(
      padding: const EdgeInsets.all(14),
      borderColor: hasUpdate
          ? AppColors.primary.withValues(alpha: 0.45)
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  hasUpdate
                      ? Icons.system_update_rounded
                      : Icons.verified_rounded,
                  color: hasUpdate ? AppColors.primary : AppColors.success,
                  size: 21,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'نسخهٔ نصب‌شده: ${updates.currentVersionName}',
                      style: const TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (hasUpdate && info.changelog.isNotEmpty && !downloading) ...[
            const SizedBox(height: 10),
            Text(
              info.changelog,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
            ),
          ],
          if (hasUpdate && !downloading && !installing) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: updates.downloadAndInstall,
                icon: const Icon(Icons.system_update_rounded, size: 18),
                label: Text(error != null ? 'تلاش دوباره برای نصب' : 'دانلود و نصب به‌روزرسانی'),
              ),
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
            const SizedBox(height: 10),
            Text(
              message,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppColors.success, height: 1.7),
            ),
          ],
          if (error != null && error.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              error,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppColors.danger, height: 1.7),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : () => updates.checkForUpdate(manual: true),
                icon: checking
                    ? const SizedBox(
                        width: 15,
                        height: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(checking ? 'در حال بررسی…' : 'بررسی به‌روزرسانی'),
              ),
              TextButton.icon(
                onPressed: () => _openReleases(context),
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('صفحهٔ انتشار'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'به‌روزرسانی از GitHub Releases دریافت می‌شود؛ برای نصب، اجازهٔ «نصب برنامه‌های ناشناس» لازم است. نصب آپدیت ممکن است VPN را قطع کند.',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(fontSize: 10.5, height: 1.7),
          ),
        ],
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  const _ContactRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onCopy,
    required this.onOpen,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback onCopy;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.primary, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 10.5),
                ),
                const SizedBox(height: 2),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: SelectableText(
                    value,
                    style: const TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'کپی',
            onPressed: onCopy,
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
          IconButton(
            tooltip: 'باز کردن',
            onPressed: onOpen,
            icon: const Icon(Icons.open_in_new_rounded, size: 19),
          ),
        ],
      ),
    );
  }
}
