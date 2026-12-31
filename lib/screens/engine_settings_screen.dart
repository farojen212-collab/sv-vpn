import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/engine_options_service.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/screen_header.dart';

/// Real launch settings for the bundled free engines:
/// WARP (Aether 2.5.0 protocol/scan/IP/carrier/ECH/fragment/noize/exit filter)
/// and Tor (country, bridge mode/manual bridges, timeouts). Every value is
/// persisted and forwarded to the native core on the next connection.
class EngineSettingsScreen extends StatefulWidget {
  const EngineSettingsScreen({super.key, required this.options});

  final EngineOptionsService options;

  @override
  State<EngineSettingsScreen> createState() => _EngineSettingsScreenState();
}

class _EngineSettingsScreenState extends State<EngineSettingsScreen> {
  late WarpOptions _warp;
  late TorOptions _tor;
  bool _saving = false;

  final _ech = TextEditingController();
  final _exitLoc = TextEditingController();
  final _exitLocSecs = TextEditingController();
  final _fragmentSize = TextEditingController();
  final _fragmentDelay = TextEditingController();
  final _keepalive = TextEditingController();
  final _staleSecs = TextEditingController();
  final _validateSecs = TextEditingController();
  final _reconnectSecs = TextEditingController();
  final _peer = TextEditingController();
  final _wgPeer = TextEditingController();
  final _nat64 = TextEditingController();

  final _torCountry = TextEditingController();
  final _torBridges = TextEditingController();
  final _torDirect = TextEditingController();
  final _torStall = TextEditingController();
  final _torBridge = TextEditingController();

  @override
  void initState() {
    super.initState();
    _warp = widget.options.warp;
    _tor = widget.options.tor;
    _fillControllers();
  }

  void _fillControllers() {
    _ech.text = _warp.ech;
    _exitLoc.text = _warp.exitLoc;
    _exitLocSecs.text = '${_warp.exitLocSecs}';
    _fragmentSize.text = _warp.fragmentSize > 0 ? '${_warp.fragmentSize}' : '';
    _fragmentDelay.text =
        _warp.fragmentDelay > 0 ? '${_warp.fragmentDelay}' : '';
    _keepalive.text = '${_warp.keepalive}';
    _staleSecs.text = '${_warp.staleSecs}';
    _validateSecs.text = _warp.validateSecs > 0 ? '${_warp.validateSecs}' : '';
    _reconnectSecs.text =
        _warp.reconnectSecs > 0 ? '${_warp.reconnectSecs}' : '';
    _peer.text = _warp.peer;
    _wgPeer.text = _warp.wgPeer;
    _nat64.text = _warp.nat64;
    _torCountry.text = _tor.country;
    _torBridges.text = _tor.bridgeLines;
    _torDirect.text = '${_tor.directSecs}';
    _torStall.text = '${_tor.stallSecs}';
    _torBridge.text = '${_tor.bridgeSecs}';
  }

  @override
  void dispose() {
    for (final c in [
      _ech,
      _exitLoc,
      _exitLocSecs,
      _fragmentSize,
      _fragmentDelay,
      _keepalive,
      _staleSecs,
      _validateSecs,
      _reconnectSecs,
      _peer,
      _wgPeer,
      _nat64,
      _torCountry,
      _torBridges,
      _torDirect,
      _torStall,
      _torBridge,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int _int(TextEditingController c, int fallback) {
    final raw = c.text.trim();
    if (raw.isEmpty) return fallback;
    return int.tryParse(raw) ?? fallback;
  }

  Future<void> _save() async {
    final ech = _ech.text.trim();
    if (ech.isNotEmpty &&
        ech != 'auto' &&
        !RegExp(r'^[A-Za-z0-9+/=_-]{8,4096}$').hasMatch(ech)) {
      showAppSnack(
        context,
        'مقدار ECH باید خالی، auto یا یک ECHConfigList معتبر base64 باشد.',
        error: true,
      );
      return;
    }
    final exitLoc = _exitLoc.text.trim();
    if (exitLoc.isNotEmpty &&
        !RegExp(r'^[A-Za-z0-9!, _-]{1,120}$').hasMatch(exitLoc)) {
      showAppSnack(
        context,
        'فیلتر کشور خروجی فقط می‌تواند کد دوحرفی، کاما، خط تیره و علامت تعجب داشته باشد. مثال: !IR,AZ,RU',
        error: true,
      );
      return;
    }
    for (final entry in {
      'peer': _peer.text.trim(),
      'wgPeer': _wgPeer.text.trim(),
    }.entries) {
      if (entry.value.isNotEmpty &&
          !RegExp(r'^[A-Za-z0-9_.:\[\]-]{3,80}$').hasMatch(entry.value)) {
        showAppSnack(
          context,
          'مقدار ${entry.key} باید یک endpoint معتبر مثل 1.2.3.4:2408 باشد.',
          error: true,
        );
        return;
      }
    }
    final nat64 = _nat64.text.trim();
    if (nat64.isNotEmpty &&
        !RegExp(r'^[A-Za-z0-9_.:\[\]=,-]{1,140}$').hasMatch(nat64)) {
      showAppSnack(context, 'مقدار NAT64 معتبر نیست.', error: true);
      return;
    }
    final country = _torCountry.text
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z]'), '');
    if (country.length != 2) {
      showAppSnack(
        context,
        'کد کشور تور باید دو حرف انگلیسی باشد (مثل ir یا de).',
        error: true,
      );
      return;
    }

    final fragment = _warp.fragment;
    final nextWarp = WarpOptions(
      protocol: _warp.protocol,
      scan: _warp.scan,
      ip: _warp.ip,
      transport: _warp.transport,
      ech: ech,
      fragment: fragment,
      fragmentSize: fragment
          ? _int(_fragmentSize, 0).clamp(0, 65535)
          : 0,
      fragmentDelay: fragment
          ? _int(_fragmentDelay, 0).clamp(0, 10000)
          : 0,
      noize: _warp.noize,
      keepalive: _int(_keepalive, 5).clamp(0, 3600),
      staleSecs: _int(_staleSecs, 120).clamp(10, 3600),
      validateSecs: _int(_validateSecs, 0).clamp(0, 3600),
      reconnectSecs: _int(_reconnectSecs, 0).clamp(0, 3600),
      quickReconnect: _warp.quickReconnect,
      exitLoc: exitLoc,
      exitLocSecs: _int(_exitLocSecs, 60).clamp(5, 3600),
      peer: _peer.text.trim(),
      wgPeer: _wgPeer.text.trim(),
      nat64: nat64,
    );
    final nextTor = TorOptions(
      country: country,
      bridgeMode: _tor.bridgeMode,
      bridgeLines: _torBridges.text,
      directSecs: _int(_torDirect, 45).clamp(15, 150),
      stallSecs: _int(_torStall, 75).clamp(20, 240),
      bridgeSecs: _int(_torBridge, 180).clamp(45, 360),
    );
    setState(() => _saving = true);
    await widget.options.saveWarp(nextWarp);
    await widget.options.saveTor(nextTor);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _warp = nextWarp;
      _tor = nextTor;
    });
    final manualNote = nextTor.bridgeMode == 'manual' &&
            TorOptions.parseBridgeLines(nextTor.bridgeLines).isEmpty
        ? ' پل دستی خالی بود؛ حالت خودکار استفاده می‌شود.'
        : '';
    showAppSnack(
      context,
      'تنظیمات موتورها ذخیره شد؛ در اتصال بعدی اعمال می‌شود.$manualNote',
    );
  }

  Future<void> _reset() async {
    await widget.options.reset();
    if (!mounted) return;
    setState(() {
      _warp = widget.options.warp;
      _tor = widget.options.tor;
      _fillControllers();
    });
    showAppSnack(context, 'تنظیمات موتورها به پیش‌فرض برگشت.');
  }

  Widget _card({required Widget child}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: AppCard(child: child),
      );

  Widget _label(String text, {String? helper}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: const TextStyle(
                fontFamily: 'Vazirmatn',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.onSurface,
              ),
            ),
            if (helper != null) ...[
              const SizedBox(height: 2),
              Text(helper, style: Theme.of(context).textTheme.bodySmall),
            ],
          ],
        ),
      );

  Widget _chips({
    required List<String> values,
    required String selected,
    required String Function(String) label,
    required ValueChanged<String> onSelected,
  }) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final v in values)
          OptionChip(
            label: label(v),
            selected: v == selected,
            onTap: () => setState(() => onSelected(v)),
          ),
      ],
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    String? suffix,
    String? helper,
    bool enabled = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        enabled: enabled,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          suffixText: suffix,
        ),
      ),
    );
  }

  Widget _textField(
    TextEditingController controller,
    String label, {
    String? helper,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          helperText: helper,
          helperMaxLines: 4,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final protocol = _warp.protocol;
    final isMasque = protocol == 'masque';
    final isWgFamily = protocol == 'wg' || protocol == 'gool';
    final carrier = protocol == 'masque' || protocol == 'gool';
    final manualBridgeCount =
        TorOptions.parseBridgeLines(_torBridges.text).length;

    return Scaffold(
      backgroundColor: AppColors.bg,
      body: PageBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: [
              SubScreenHeader(
                title: 'تنظیمات موتورها',
                subtitle: 'گزینه‌های واقعی WARP (Aether) و Tor',
                trailing: IconButton(
                  tooltip: 'بازنشانی',
                  onPressed: _saving ? null : _reset,
                  icon: const Icon(Icons.restart_alt_rounded),
                ),
              ),
              const AppCard(
                padding: EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      color: AppColors.primary,
                      size: 20,
                    ),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'این گزینه‌ها مستقیماً به موتور داخلی Aether 2.5.0 داده می‌شوند. اگر الان به WARP یا Tor وصل هستی، ابتدا قطع کن و دوباره وصل شو تا مقادیر جدید اعمال شوند.',
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 12,
                          height: 1.7,
                          color: AppColors.mutedStrong,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF6821F).withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.cloud_rounded,
                            color: Color(0xFFF6821F),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'WARP / Aether 2.5.0',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                'پروتکل، اسکن، حامل، ECH، تکه‌تکه‌سازی و فیلتر خروجی',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _label(
                      'پروتکل',
                      helper: isMasque
                          ? 'MASQUE: ترافیک HTTPS روی HTTP/3 یا HTTP/2؛ مناسب فیلترینگ شدید.'
                          : protocol == 'wg'
                              ? 'WireGuard: تونل کلاسیک WARP؛ سبک‌تر ولی زودتر شناسایی می‌شود.'
                              : 'WARP-in-WARP (gool): یک تونل WireGuard داخل MASQUE؛ مقاوم‌تر و کندتر.',
                    ),
                    _chips(
                      values: WarpOptions.protocolChoices,
                      selected: protocol,
                      label: WarpOptions.protocolLabel,
                      onSelected: (v) {
                        setState(() {
                          _warp = _warp.copyWith(protocol: v);
                        });
                      },
                    ),
                    const SizedBox(height: 16),
                    _label(
                      'حالت اسکن سرور',
                      helper:
                          'توربو سریع‌ترین است؛ ironclad برای هر کاندید تونل واقعی می‌سازد و داده عبور می‌دهد (کندترین و مطمئن‌ترین).',
                    ),
                    _chips(
                      values: WarpOptions.scanChoices,
                      selected: _warp.scan,
                      label: WarpOptions.scanLabel,
                      onSelected: (v) =>
                          setState(() => _warp = _warp.copyWith(scan: v)),
                    ),
                    const SizedBox(height: 16),
                    _label('نسخهٔ IP'),
                    _chips(
                      values: WarpOptions.ipChoices,
                      selected: _warp.ip,
                      label: WarpOptions.ipLabel,
                      onSelected: (v) =>
                          setState(() => _warp = _warp.copyWith(ip: v)),
                    ),
                    if (carrier) ...[
                      const SizedBox(height: 16),
                      _label(
                        'حامل (فقط MASQUE و gool)',
                        helper: isMasque || protocol == 'gool'
                            ? 'خودکار نردبان HTTP/3، HTTP/2، HTTP/2+تکه‌تکه و HTTP/2+نیمه‌پایتون را طبق حامل به‌خاطرسپرده امتحان می‌کند.'
                            : null,
                      ),
                      _chips(
                        values: WarpOptions.transportChoices,
                        selected: _warp.transport,
                        label: WarpOptions.transportLabel,
                        onSelected: (v) =>
                            setState(() => _warp = _warp.copyWith(transport: v)),
                      ),
                      const SizedBox(height: 16),
                      _label(
                        'ECH (رمزنگاری ClientHello)',
                        helper:
                            'خالی = خاموش؛ auto = خودکار؛ یا ECHConfigList معتبر base64. فقط وقتی حامل HTTP/2 یا gool فعال باشد اثر کامل دارد.',
                      ),
                      _textField(
                        _ech,
                        'ECH',
                        helper: 'خالی، auto یا base64',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'تکه‌تکه‌سازی ClientHello در HTTP/2',
                          style: TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'ارسال ClientHello در چند تکه برای عبور از DPI؛ در نردبان خودکار، ردهٔ «HTTP/2 + fragment» همیشه این کار را انجام می‌دهد.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        value: _warp.fragment,
                        onChanged: (v) =>
                            setState(() => _warp = _warp.copyWith(fragment: v)),
                      ),
                      if (_warp.fragment) ...[
                        _numberField(
                          _fragmentSize,
                          'اندازهٔ هر تکه (بایت)',
                          helper: 'خالی = پیش‌فرض موتور؛ محدودهٔ مجاز ۱ تا ۶۵۵۳۵',
                        ),
                        _numberField(
                          _fragmentDelay,
                          'تأخیر بین تکه‌ها (میلی‌ثانیه)',
                          helper: 'خالی = پیش‌فرض موتور؛ محدودهٔ مجاز ۱ تا ۱۰۰۰۰',
                        ),
                      ],
                    ],
                    const SizedBox(height: 8),
                    if (!isMasque) ...[
                      _label(
                        'پروفایل Noize (پنهان‌سازی WireGuard)',
                        helper:
                            'off | light | balanced | aggressive — پیش‌فرض موتور برای WireGuard/gool مقدار balanced است. مقدار firewall فقط برای MASQUE است.',
                      ),
                      _chips(
                        values: WarpOptions.noizeChoices,
                        selected: _warp.noize,
                        label: WarpOptions.noizeLabel,
                        onSelected: (v) =>
                            setState(() => _warp = _warp.copyWith(noize: v)),
                      ),
                      const SizedBox(height: 16),
                    ] else ...[
                      const Text(
                        'پروفایل Noize برای MASQUE: firewall (پیش‌فرض موتور).',
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 11.5,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (isWgFamily) ...[
                      Row(
                        children: [
                          Expanded(
                            child: _numberField(
                              _keepalive,
                              'Keepalive (ثانیه)',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _numberField(
                              _staleSecs,
                              'آستانهٔ Stale (ثانیه)',
                              helper: 'پیش‌فرض 120',
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (isMasque)
                      Row(
                        children: [
                          Expanded(
                            child: _numberField(
                              _validateSecs,
                              'اعتبارسنجی (ثانیه)',
                              helper: 'خالی = پیش‌فرض',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _numberField(
                              _reconnectSecs,
                              'Reconnect (ثانیه)',
                              helper: 'خالی = پیش‌فرض',
                            ),
                          ),
                        ],
                      ),
                    if (protocol == 'gool')
                      _textField(
                        _nat64,
                        'NAT64 (برای gool)',
                        helper: 'خالی = auto؛ یا مشخصهٔ NAT64 مثل 64:ff9b::/96',
                      ),
                    _textField(
                      _exitLoc,
                      'فیلتر کشور خروجی (AETHER_EXIT_LOC)',
                      helper:
                          'خالی = بدون فیلتر. برای رد کردن کشورها از ! استفاده کن: !IR,AZ,RU — برای فقط این کشورها: DE,SE. Aether کشور خروجی واقعی را از داخل تونل بررسی می‌کند.',
                    ),
                    _numberField(
                      _exitLocSecs,
                      'فاصلهٔ بررسی کشور خروجی (ثانیه)',
                      helper: 'پیش‌فرض 60؛ حداقل 5',
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _textField(
                            _peer,
                            'Peer اجباری (اختیاری)',
                            helper: 'ip:port',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _textField(
                            _wgPeer,
                            'WG Peer اجباری (اختیاری)',
                            helper: 'ip:port',
                          ),
                        ),
                      ],
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'اتصال مجدد سریع',
                        style: TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        'AETHER_QUICK_RECONNECT: در صورت افت تونل، سریع دوباره وصل شو.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      value: _warp.quickReconnect,
                      onChanged: (v) => setState(
                        () => _warp = _warp.copyWith(quickReconnect: v),
                      ),
                    ),
                  ],
                ),
              ),
              _card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: const Color(0xFF6B3FA0).withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: const Icon(
                            Icons.privacy_tip_rounded,
                            color: Color(0xFFB388FF),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Tor / Arti',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                'کشور پل، پل‌های دستی و زمان‌بندی مسیرها',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _textField(
                      _torCountry,
                      'کشور برای دریافت پل از BridgeDB',
                      helper: 'کد دوحرفی ISO؛ پیش‌فرض ir (ایران)',
                    ),
                    _label(
                      'حالت پل',
                      helper:
                          'خودکار: ابتدا مسیر مستقیم، سپس پل‌های خودکار BridgeDB. بدون پل: فقط مسیر مستقیم. پل‌های دستی: فقط خطوطی که وارد می‌کنی.',
                    ),
                    _chips(
                      values: TorOptions.bridgeModes,
                      selected: _tor.bridgeMode,
                      label: TorOptions.bridgeModeLabel,
                      onSelected: (v) =>
                          setState(() => _tor = _tor.copyWith(bridgeMode: v)),
                    ),
                    const SizedBox(height: 14),
                    _textField(
                      _torBridges,
                      'خطوط پل دستی (هر خط یک پل)',
                      helper:
                          'مثال: obfs4 192.0.2.55:38114 316E64... cert=... iat-mode=0 — خطوط با ; یا newline جدا می‌شوند. خطوط Bridge از ابتدا حذف می‌شوند. پل‌های obfs4 با lyrebird داخلی پشتیبانی می‌شوند؛ اتصال‌کنندهٔ snowflake در این بسته نیست.',
                      maxLines: 4,
                    ),
                    Text(
                      'تعداد پل‌های دستی شناسایی‌شده: $manualBridgeCount',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _numberField(
                            _torDirect,
                            'مهلت مسیر مستقیم (ثانیه)',
                            helper: '15 تا 150',
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _numberField(
                            _torStall,
                            'مهلت توقف (ثانیه)',
                            helper: '20 تا 240',
                          ),
                        ),
                      ],
                    ),
                    _numberField(
                      _torBridge,
                      'مهلت پل (ثانیه)',
                      helper: '45 تا 360؛ مجموع زمان‌ها در بودجهٔ اتصال لحاظ می‌شود.',
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.save_rounded),
                label: const Text('ذخیره و اعمال در اتصال بعدی'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.onPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
