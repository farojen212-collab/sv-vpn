import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../services/embedded_cores_service.dart';
import '../services/native_bridge.dart';
import '../theme.dart';
import '../widgets/common.dart';

class _ServiceApp {
  const _ServiceApp({required this.name, required this.package});

  final String name;
  final String package;
}

class ServicesTab extends StatefulWidget {
  const ServicesTab({super.key, required this.app});

  final AppState app;

  @override
  State<ServicesTab> createState() => _ServicesTabState();
}

class _ServicesTabState extends State<ServicesTab> with WidgetsBindingObserver {
  static const _orbotPackage = 'org.torproject.android';
  static const _argoPackage = 'com.filtershekanha.argovpn';

  final Map<String, bool> _installed = {};
  bool _loading = true;
  int _lastTab = -1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.app.addListener(_onAppChanged);
    _refreshInstalled();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.app.removeListener(_onAppChanged);
    super.dispose();
  }

  void _onAppChanged() {
    final tab = widget.app.tab;
    if (tab == 3 && _lastTab != 3) {
      _refreshInstalled();
      widget.app.embedded.refreshLogs();
    }
    _lastTab = tab;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshInstalled();
  }

  Future<void> _refreshInstalled() async {
    final packages = <String>{_orbotPackage, _argoPackage};
    final results = await Future.wait(
      packages.map((p) async => MapEntry(p, await NativeBridge.isInstalled(p))),
    );
    if (!mounted) return;
    setState(() {
      _installed
        ..clear()
        ..addEntries(results);
      _loading = false;
    });
  }

  Future<void> _openService(_ServiceApp app) async {
    final result = await NativeBridge.openApp(package: app.package);
    if (!mounted) return;
    if (result == 'app') {
      showAppSnack(context, 'اپ رسمی ${app.name} باز شد.');
    } else if (result == 'store') {
      showAppSnack(context, 'صفحه نصب ${app.name} در گوگلپلی باز شد.');
    } else {
      showAppSnack(context, 'باز کردن ${app.name} ممکن نشد.', error: true);
    }
  }

  Future<void> _openOrbot() async {
    final result = await NativeBridge.openApp(package: _orbotPackage);
    if (!mounted) return;
    if (result == 'app') {
      showAppSnack(
        context,
        'در Orbot دکمه اتصال (Start) را بزن؛ تا وقتی Orbot وصل است VPN دیگری را روشن نکن.',
      );
    } else {
      showAppSnack(context, 'صفحه نصب Orbot در گوگلپلی باز شد.');
    }
  }

  Future<void> _openPlaySearch(String query) async {
    final url =
        'https://play.google.com/store/search?q=${Uri.encodeQueryComponent(query)}&c=apps';
    final ok = await NativeBridge.openUrl(url);
    if (!ok && mounted) {
      showAppSnack(context, 'مرورگر یا گوگلپلی در دسترس نیست.', error: true);
    }
  }

  Future<void> _openUrl(String url) async {
    final ok = await NativeBridge.openUrl(url);
    if (!ok && mounted) {
      showAppSnack(context, 'باز کردن لینک ممکن نشد.', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final orbotInstalled = _installed[_orbotPackage] ?? false;
    final argoInstalled = _installed[_argoPackage] ?? false;

    return PageBackground(
      child: RefreshIndicator(
        onRefresh: _refreshInstalled,
        color: AppColors.primary,
        backgroundColor: AppColors.surface,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            16,
            MediaQuery.paddingOf(context).top + 10,
            16,
            32,
          ),
          children: [
            PageHeader(
              title: 'سرویس‌های داخلی و منابع',
              subtitle:
                  'WARP، سایفون توربو، Tor، Geph، URnetwork و Lantern داخل برنامه — رایگان',
              trailing: IconButton(
                tooltip: 'بررسی دوباره نصب بودن اپها',
                onPressed: _refreshInstalled,
                icon: _loading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
            ),
            _EmbeddedCoresSection(app: widget.app),
            const SizedBox(height: 18),
            _IntegratedSourcesCard(app: widget.app),
            const SizedBox(height: 22),
            const SectionTitle(
              'گزینهٔ جایگزین تور: Orbot',
              subtitle:
                  'هستهٔ Tor داخل SV VPN فعال است؛ اگر Orbot رسمی را ترجیح می‌دهی، از این بخش باز یا نصبش کن. در اندروید فقط یک VPN می‌تواند هم‌زمان فعال باشد.',
            ),
            _TorCard(
              installed: orbotInstalled,
              onOpen: _openOrbot,
              onGithub: () => _openUrl(
                'https://github.com/guardianproject/orbot/releases/latest',
              ),
            ),
            const SizedBox(height: 22),
            const SectionTitle(
              'کانفیگ‌محور: Argo، Mask و Mami',
              subtitle:
                  'این سرویس‌ها متن‌باز نیستند و هستهٔ قابل جاسازی ندارند؛ اما لینک‌ها و اشتراک‌های VLESS/VMess/Trojan/Shadowsocks آن‌ها را در تب «سرورها» وارد کن تا واقعاً با sing-box داخل SV VPN وصل شوند.',
            ),
            _ConfigServiceCard(
              icon: Icons.explore_rounded,
              color: AppColors.cyan,
              name: 'Argo VPN (ارگو)',
              description:
                  'اپ ارگو کانفیگ‌های VLESS/VMess (از جمله تونل‌های Argo/Cloudflare) ارائه می‌دهد. کانفیگ یا اشتراکش را در بخش سرورها وارد کن؛ نیازی به نصب اپ جداگانه نیست.',
              installed: argoInstalled,
              primaryLabel: 'افزودن کانفیگ Argo در سرورها',
              onPrimary: () => widget.app.goTab(1),
              secondaryLabel: argoInstalled
                  ? 'باز کردن اپ رسمی'
                  : 'جست‌وجوی Argo در گوگل‌پلی',
              onSecondary: () => argoInstalled
                  ? _openService(
                      const _ServiceApp(
                        name: 'Argo VPN',
                        package: _argoPackage,
                      ),
                    )
                  : _openPlaySearch('Argo VPN'),
            ),
            const SizedBox(height: 10),
            _ConfigServiceCard(
              icon: Icons.masks_rounded,
              color: AppColors.accent,
              name: 'Mask VPN (ماسک)',
              description:
                  'سرویس ماسک معمولاً کانفیگ V2Ray/VLESS/VMess یا لینک اشتراک می‌دهد. لینک یا اشتراک آن را در بخش سرورها اضافه کن تا از داخل SV VPN وصل شود.',
              installed: null,
              primaryLabel: 'افزودن کانفیگ Mask در سرورها',
              onPrimary: () => widget.app.goTab(1),
              secondaryLabel: 'جست‌وجوی Mask در گوگل‌پلی',
              onSecondary: () => _openPlaySearch('Mask VPN'),
            ),
            const SizedBox(height: 10),
            _ConfigServiceCard(
              icon: Icons.favorite_rounded,
              color: Color(0xFFFB7185),
              name: 'Mami VPN (مامی)',
              description:
                  'اگر کانفیگ یا لینک اشتراک Mami را داری (vless://، vmess://، trojan:// یا لینک ساب)، آن را در بخش سرورها وارد کن تا داخل SV VPN اجرا شود.',
              installed: null,
              primaryLabel: 'افزودن کانفیگ Mami در سرورها',
              onPrimary: () => widget.app.goTab(1),
              secondaryLabel: 'جست‌وجوی Mami در گوگل‌پلی',
              onSecondary: () => _openPlaySearch('Mami VPN'),
            ),
            const SizedBox(height: 18),
            const _WhyNote(),
          ],
        ),
      ),
    );
  }
}

class _EmbeddedCoresSection extends StatelessWidget {
  const _EmbeddedCoresSection({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle(
          'هسته‌های داخلی رایگان',
          subtitle:
              'WARP، سایفون توربو، Tor، Geph، URnetwork و Lantern داخل خود SV VPN اجرا می‌شوند و ترافیک دستگاه را از شبکهٔ رایگانشان عبور می‌دهند. Geph روی arm64-v8a و armeabi-v7a و URnetwork و Lantern فقط روی arm64-v8a هستند؛ URnetwork پس از پذیرش قوانین حساب فوری می‌سازد و Lantern حساب رایگان فوری دارد.',
        ),
        ListenableBuilder(
          listenable: app.embedded,
          builder: (context, _) {
            final emb = app.embedded;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!emb.loaded)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: LinearProgressIndicator(minHeight: 3),
                  ),
                for (final kind in EmbeddedCoreKind.values) ...[
                  _EmbeddedCoreCard(app: app, kind: kind),
                  const SizedBox(height: 10),
                ],
                _EmbeddedWhyCard(embedded: emb),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _EmbeddedCoreCard extends StatefulWidget {
  const _EmbeddedCoreCard({required this.app, required this.kind});

  final AppState app;
  final EmbeddedCoreKind kind;

  @override
  State<_EmbeddedCoreCard> createState() => _EmbeddedCoreCardState();
}

class _EmbeddedCoreCardState extends State<_EmbeddedCoreCard> {
  static const _urTermsUrl = 'https://ur.network/terms';

  Map<String, dynamic>? _urAccount;
  bool _urBusy = false;

  AppState get app => widget.app;
  EmbeddedCoreKind get kind => widget.kind;

  @override
  void initState() {
    super.initState();
    if (kind == EmbeddedCoreKind.urnetwork) _refreshUrAccount();
  }

  Color get _color => switch (kind) {
        EmbeddedCoreKind.warp => const Color(0xFFF6821F),
        EmbeddedCoreKind.psiphon => const Color(0xFFE5533D),
        EmbeddedCoreKind.tor => AppColors.accent,
        EmbeddedCoreKind.geph => AppColors.success,
        EmbeddedCoreKind.urnetwork => AppColors.primary,
        EmbeddedCoreKind.lantern => const Color(0xFF7DD3FC),
      };

  IconData get _icon => switch (kind) {
        EmbeddedCoreKind.warp => Icons.cloud_rounded,
        EmbeddedCoreKind.psiphon => Icons.vpn_lock_rounded,
        EmbeddedCoreKind.tor => Icons.privacy_tip_rounded,
        EmbeddedCoreKind.geph => Icons.blur_on_rounded,
        EmbeddedCoreKind.urnetwork => Icons.hub_rounded,
        EmbeddedCoreKind.lantern => Icons.wb_twilight_rounded,
      };

  Future<void> _refreshUrAccount() async {
    final info = await NativeBridge.urnetworkAccountInfo();
    if (!mounted) return;
    setState(() => _urAccount = info);
  }

  Future<void> _connect() async {
    if (kind == EmbeddedCoreKind.urnetwork) {
      final ready = await _ensureUrAccount();
      if (!ready || !mounted) return;
    }
    showAppSnack(
      context,
      'در حال آماده‌سازی ${kind.shortName}… برای لغو دوباره بزن.',
    );
    await app.embedded.connect(kind);
    if (kind == EmbeddedCoreKind.urnetwork && mounted) _refreshUrAccount();
  }

  Future<bool> _askUrTerms() async {
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final bodyStyle = Theme.of(dialogContext)
            .textTheme
            .bodySmall
            ?.copyWith(height: 1.75);
        return AlertDialog(
          title: const Text('ساخت حساب رایگان URnetwork'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'URnetwork یک شبکهٔ رایگان هم‌تابه‌همتا از دستگاه‌های ارائه‌دهنده است و SV VPN با SDK رسمی URnetwork به آن وصل می‌شود.',
                  style: bodyStyle,
                ),
                const SizedBox(height: 8),
                Text(
                  'برای ادامه باید «قوانین خدمات URnetwork» (BringYour, Inc.) را بپذیری. با زدن «می‌پذیرم و حساب می‌سازم»، یک حساب فوری بدون ایمیل و رمز عبور ساخته می‌شود و یک عبارت بازیابی به تو نشان داده می‌شود.',
                  style: bodyStyle,
                ),
                const SizedBox(height: 8),
                Text(
                  '• عبارت بازیابی را جای امن نگه دار؛ تنها راه ورود دوباره به همین حساب است.\n'
                  '• عبارت بازیابی و توکن حساب در حافظهٔ خصوصی همین برنامه ذخیره می‌شوند (رمزنگاری سخت‌افزاری نمی‌شوند).\n'
                  '• طرح رایگان URnetwork سهمیهٔ دادهٔ روزانه دارد و ممکن است محدودیت دستگاه یا سرعت داشته باشد.',
                  style: bodyStyle,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () async {
                      final ok = await NativeBridge.openUrl(_urTermsUrl);
                      if (!ok && dialogContext.mounted) {
                        showAppSnack(
                          dialogContext,
                          'مرورگر در دسترس نیست. نشانی قوانین: $_urTermsUrl',
                          error: true,
                        );
                      }
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('مشاهدهٔ قوانین URnetwork'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('انصراف'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('می‌پذیرم و حساب می‌سازم'),
            ),
          ],
        );
      },
    );
    return accepted == true;
  }

  Future<void> _showUrSeedDialog(
    String seed, {
    bool created = false,
  }) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final bodyStyle = Theme.of(dialogContext)
            .textTheme
            .bodySmall
            ?.copyWith(height: 1.7);
        return AlertDialog(
          title: Text(
            created ? 'حساب URnetwork ساخته شد' : 'عبارت بازیابی URnetwork',
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'این عبارت بازیابی تنها راه ورود دوباره به حساب URnetwork توست. آن را جای امن نگه دار؛ اگر گوشی را عوض کنی یا حساب از برنامه پاک شود، فقط با همین عبارت می‌توانی برگردی.',
                  style: bodyStyle,
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.maxFinite,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: AppColors.border.withValues(alpha: 0.8),
                    ),
                  ),
                  child: SelectableText(
                    seed,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      height: 1.7,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'این عبارت در حافظهٔ خصوصی همین برنامه ذخیره می‌شود (رمزنگاری سخت‌افزاری نمی‌شود) و فقط برای ورود دوباره به URnetwork استفاده می‌شود.',
                  style: bodyStyle,
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: seed));
                if (dialogContext.mounted) {
                  showAppSnack(dialogContext, 'عبارت بازیابی کپی شد.');
                }
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: const Text('کپی'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('ذخیره کردم؛ بستن'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showUrErrorDialog(String title, String message) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(
          message,
          style: Theme.of(dialogContext)
              .textTheme
              .bodySmall
              ?.copyWith(height: 1.7),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('باشه'),
          ),
        ],
      ),
    );
  }

  Future<bool> _ensureUrAccount() async {
    if (_urBusy) return false;
    final info = await NativeBridge.urnetworkAccountInfo();
    if (!mounted) return false;
    setState(() => _urAccount = info);
    if (info?['hasAccount'] == true) return true;
    if (info == null) {
      showAppSnack(context, 'وضعیت حساب URnetwork خوانده نشد.', error: true);
      return false;
    }
    final accepted = await _askUrTerms();
    if (!mounted || !accepted) return false;
    setState(() => _urBusy = true);
    showAppSnack(
      context,
      'در حال ساخت حساب رایگان URnetwork… (ممکن است تا یک دقیقه طول بکشد)',
    );
    Map<String, dynamic> result;
    try {
      result = await NativeBridge.urnetworkCreateAccount();
    } catch (e) {
      result = {'ok': false, 'error': e.toString()};
    }
    if (!mounted) return false;
    setState(() => _urBusy = false);
    if (result['ok'] != true) {
      final error =
          (result['error'] as String?) ?? 'ساخت حساب URnetwork کامل نشد.';
      await _showUrErrorDialog('حساب URnetwork ساخته نشد', error);
      await _refreshUrAccount();
      return false;
    }
    final seed = (result['seed'] as String?)?.trim() ?? '';
    await _refreshUrAccount();
    if (!mounted) return false;
    if (seed.isNotEmpty) {
      await _showUrSeedDialog(seed, created: true);
    } else {
      showAppSnack(
        context,
        'حساب URnetwork ساخته شد، اما عبارت بازیابی دریافت نشد؛ اگر اتصال رد شد با حساب جدید دوباره تلاش کن.',
        error: true,
      );
    }
    return true;
  }

  Future<void> _restoreUrAccount() async {
    if (_urBusy) return;
    final controller = TextEditingController();
    final phrase = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('بازیابی حساب URnetwork'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'اگر قبلاً حساب URnetwork ساخته‌ای، عبارت بازیابی آن را اینجا وارد کن تا دوباره وارد شوی و اتصال ممکن شود.',
              style: Theme.of(dialogContext)
                  .textTheme
                  .bodySmall
                  ?.copyWith(height: 1.7),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              minLines: 2,
              maxLines: 4,
              textDirection: TextDirection.ltr,
              decoration: const InputDecoration(
                hintText: 'کلمات عبارت بازیابی، با فاصله',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('انصراف'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('بازیابی'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || phrase == null) return;
    if (phrase.isEmpty) {
      showAppSnack(context, 'عبارت بازیابی خالی است.', error: true);
      return;
    }
    setState(() => _urBusy = true);
    showAppSnack(context, 'در حال ورود با عبارت بازیابی URnetwork…');
    Map<String, dynamic> result;
    try {
      result = await NativeBridge.urnetworkRestoreAccount(phrase);
    } catch (e) {
      result = {'ok': false, 'error': e.toString()};
    }
    if (!mounted) return;
    setState(() => _urBusy = false);
    if (result['ok'] == true) {
      final name = (result['name'] as String?)?.trim() ?? '';
      showAppSnack(
        context,
        name.isEmpty
            ? 'حساب URnetwork بازیابی شد.'
            : 'حساب URnetwork «$name» بازیابی شد.',
      );
      await _refreshUrAccount();
    } else {
      final error =
          (result['error'] as String?) ?? 'عبارت بازیابی پذیرفته نشد.';
      await _showUrErrorDialog('بازیابی حساب URnetwork ممکن نشد', error);
    }
  }

  Future<void> _showUrSeed() async {
    final seed = await NativeBridge.urnetworkSeed();
    if (!mounted) return;
    if (seed == null || seed.isEmpty) {
      showAppSnack(
        context,
        'عبارت بازیابی روی این گوشی ذخیره نشده است.',
        error: true,
      );
      return;
    }
    await _showUrSeedDialog(seed);
  }

  Widget _buildUrAccountBox() {
    final info = _urAccount;
    final hasAccount = info?['hasAccount'] == true;
    final seedAvailable = info?['seedAvailable'] == true;
    final name = (info?['name'] as String?)?.trim() ?? '';
    final String status;
    if (info == null) {
      status = 'وضعیت حساب URnetwork در حال خواندن…';
    } else if (hasAccount) {
      status =
          'حساب URnetwork${name.isEmpty ? '' : ' «$name»'} روی این گوشی فعال است.';
    } else {
      status =
          'هنوز حساب URnetwork روی این گوشی نیست؛ با زدن «اتصال» قوانین URnetwork را می‌بینی و حساب فوری ساخته می‌شود یا می‌توانی عبارت بازیابی را وارد کنی.';
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.border.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            status,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  height: 1.65,
                  fontSize: 11.5,
                  color: hasAccount ? AppColors.success : null,
                ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: _urBusy ? null : _restoreUrAccount,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
                icon: const Icon(Icons.restore_rounded, size: 15),
                label: const Text(
                  'بازیابی حساب URnetwork',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
              if (hasAccount && seedAvailable)
                OutlinedButton.icon(
                  onPressed: _urBusy ? null : _showUrSeed,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                  ),
                  icon: const Icon(Icons.key_rounded, size: 15),
                  label: const Text(
                    'نمایش عبارت بازیابی',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
            ],
          ),
          if (_urBusy) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 3),
          ],
        ],
      ),
    );
  }

  void _showLogs(BuildContext context) {
    final logs = app.embedded.logs;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('گزارش ${kind.shortName}'),
        content: SizedBox(
          width: double.maxFinite,
          height: 340,
          child: logs.isEmpty
              ? Center(
                  child: Text(
                    'هنوز گزارشی نیست.',
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                  ),
                )
              : ListView.separated(
                  itemCount: logs.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 4),
                  itemBuilder: (context, index) => SelectableText(
                    logs[index],
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      height: 1.45,
                      color: AppColors.muted,
                    ),
                  ),
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('بستن'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final emb = app.embedded;
    final connected = emb.isKindConnected(kind);
    final starting = emb.isKindStarting(kind);
    final stopping = emb.isKindStopping(kind);
    final errored = emb.isKindError(kind);
    final available = emb.isAvailable(kind);
    final busyGlobal = emb.isConnecting || emb.isStopping;
    final hasLogs =
        emb.logs.isNotEmpty && (starting || connected || errored);

    final InfoBadge badge;
    if (connected) {
      badge = const InfoBadge(label: 'متصل', color: AppColors.success);
    } else if (starting) {
      badge = const InfoBadge(label: 'در حال اتصال', color: AppColors.warning);
    } else if (stopping) {
      badge = const InfoBadge(label: 'در حال قطع', color: AppColors.warning);
    } else if (errored) {
      badge = const InfoBadge(label: 'خطا', color: AppColors.danger);
    } else {
      badge = InfoBadge(
        label: available ? 'رایگان' : 'ناموجود',
        color: available ? AppColors.primary : AppColors.muted,
      );
    }

    Widget actionButton;
    if (starting) {
      actionButton = FilledButton.tonalIcon(
        onPressed: () => emb.disconnect(),
        icon: const Icon(Icons.close_rounded, size: 18),
        label: const Text('لغو اتصال'),
      );
    } else if (stopping) {
      actionButton = FilledButton.tonalIcon(
        onPressed: null,
        icon: const Icon(Icons.hourglass_bottom_rounded, size: 18),
        label: const Text('در حال توقف…'),
      );
    } else if (connected) {
      actionButton = FilledButton.icon(
        onPressed: () => emb.disconnect(),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.danger.withValues(alpha: 0.16),
          foregroundColor: AppColors.danger,
        ),
        icon: const Icon(Icons.power_settings_new_rounded, size: 18),
        label: const Text('قطع اتصال'),
      );
    } else if (!available) {
      actionButton = FilledButton.tonalIcon(
        onPressed: null,
        icon: const Icon(Icons.block_rounded, size: 18),
        label: const Text('در دسترس نیست'),
      );
    } else if (errored) {
      actionButton = FilledButton.tonalIcon(
        onPressed: busyGlobal ? null : _connect,
        icon: const Icon(Icons.refresh_rounded, size: 18),
        label: const Text('تلاش دوباره'),
      );
    } else {
      actionButton = FilledButton.icon(
        onPressed: busyGlobal ? null : _connect,
        style: FilledButton.styleFrom(
          backgroundColor: _color.withValues(alpha: 0.16),
          foregroundColor: _color,
        ),
        icon: const Icon(Icons.power_settings_new_rounded, size: 18),
        label: const Text('اتصال'),
      );
    }

    return AppCard(
      padding: const EdgeInsets.all(16),
      borderColor: connected || starting
          ? _color.withValues(alpha: 0.45)
          : errored
              ? AppColors.danger.withValues(alpha: 0.35)
              : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: _color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(_icon, color: _color, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        kind.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    badge,
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            kind.description,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.75),
          ),
          if (kind == EmbeddedCoreKind.urnetwork && available) ...[
            const SizedBox(height: 10),
            _buildUrAccountBox(),
          ],
          if (!available) ...[
            const SizedBox(height: 10),
            Text(
              emb.cpuSupported
                  ? 'هستهٔ این سرویس برای پردازندهٔ این دستگاه در بستهٔ یکپارچهٔ برنامه قرار ندارد.'
                  : 'پردازندهٔ این دستگاه از هستهٔ داخلی پشتیبانی نمی‌کند.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppColors.warning, height: 1.7),
            ),
          ],
          if (starting) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: emb.progress == null
                    ? null
                    : (emb.progress! / 100).clamp(0.0, 1.0),
                minHeight: 5,
                backgroundColor: AppColors.border,
                color: _color,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              emb.progressText ?? kind.waitingMessage,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (emb.logs.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                emb.logs.last,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 10.5,
                  height: 1.4,
                  color: AppColors.muted,
                ),
              ),
            ],
          ],
          if (stopping) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 3),
          ],
          if (connected) ...[
            const SizedBox(height: 10),
            Text(
              'اتصال برقرار است؛ ترافیک کل دستگاه از این هسته عبور می‌کند.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: AppColors.success,
                    height: 1.7,
                  ),
            ),
          ],
          if (errored) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.danger.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: AppColors.danger.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.error_outline_rounded,
                    color: AppColors.danger,
                    size: 17,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      emb.error ?? 'اتصال ناموفق بود.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: const Color(0xFFF2B8C0),
                            height: 1.65,
                          ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (emb.isConnected && !connected) ...[
            const SizedBox(height: 10),
            Text(
              'هستهٔ ${emb.kind?.shortName ?? 'دیگر'} فعال است؛ با زدن اتصال، اتصال فعلی قطع و این هسته شروع می‌شود.',
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(fontSize: 11, height: 1.7),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              actionButton,
              if (hasLogs)
                OutlinedButton.icon(
                  onPressed: () => _showLogs(context),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(Icons.article_outlined, size: 17),
                  label: const Text('گزارش اتصال'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _EmbeddedWhyCard extends StatelessWidget {
  const _EmbeddedWhyCard({required this.embedded});

  final EmbeddedCoresService embedded;

  @override
  Widget build(BuildContext context) {
    final noCore = embedded.loaded &&
        !embedded.isAvailable(EmbeddedCoreKind.warp) &&
        !embedded.isAvailable(EmbeddedCoreKind.psiphon) &&
        !embedded.isAvailable(EmbeddedCoreKind.tor) &&
        !embedded.isAvailable(EmbeddedCoreKind.geph) &&
        !embedded.isAvailable(EmbeddedCoreKind.urnetwork) &&
        !embedded.isAvailable(EmbeddedCoreKind.lantern);
    return AppCard(
      color: AppColors.primary.withValues(alpha: 0.05),
      borderColor: AppColors.primary.withValues(alpha: 0.18),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.info_outline_rounded,
                color: AppColors.primary,
                size: 19,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'این هسته‌ها چطور کار می‌کنند؟',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'WARP، سایفون توربو، Tor و Geph شبکه‌های رایگان خودشان را از هسته‌های رسمی داخل SV VPN اجرا می‌کنند؛ WARP نردبان حامل‌های HTTP/3، HTTP/2، HTTP/2+تکه‌تکه و HTTP/2 نیمه‌پایتون را امتحان می‌کند و سایفون توربو روش‌های CDN، مستقیم و همهٔ پروتکل‌ها را، و هر دو اتصال را فقط پس از عبور داده از پروکسی داخلی «متصل» اعلام می‌کنند؛ Geph در بار اول یک کد حساب بی‌نام روی همین گوشی می‌سازد. URnetwork از SDK رسمی خودش (MPL-2.0) استفاده می‌کند؛ بار اول فقط بعد از پذیرش قوانین URnetwork یک حساب فوری ساخته می‌شود و عبارت بازیابی‌اش نمایش داده می‌شود (بخشی از کد این هسته با اعتبار «Original developer: mlmvpn» از MLM VPN سازگار شده است). Lantern با هستهٔ متن‌باز Radiance (GPL-3.0) داخل برنامه اجرا می‌شود و حساب رایگان فوری را خودش می‌سازد. Geph فقط روی arm64-v8a و armeabi-v7a و URnetwork و Lantern فقط روی arm64-v8a موجودند. طرح رایگان URnetwork سهمیهٔ دادهٔ روزانه دارد و ممکن است دسترسی به سرورهای URnetwork یا Lantern در شبکهٔ فعلی برقرار نشود؛ SV VPN هیچ سرور یا کانفیگ جعلی نمی‌سازد.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.8),
          ),
          if (!embedded.cpuSupported || noCore) ...[
            const SizedBox(height: 8),
            Text(
              'هستهٔ داخلی فقط روی arm64-v8a، armeabi-v7a و x86_64 در دسترس است. پردازندهٔ شناسایی‌شده: ${embedded.abi.isEmpty ? 'نامشخص' : embedded.abi}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 11,
                    color: AppColors.warning,
                    height: 1.7,
                  ),
            ),
          ],
        ],
      ),
    );
  }
}

class _IntegratedSourcesCard extends StatelessWidget {
  const _IntegratedSourcesCard({required this.app});

  final AppState app;

  static const _sources = <(String, Color)>[
    ('Outline / Shadowmere', Color(0xFF38BDF8)),
    ('Amnezia (WireGuard)', Color(0xFF4ADE80)),
    ('Mahsa NG (MCI/MTN)', Color(0xFFA78BFA)),
    ('OpenRay', Color(0xFF34D399)),
    ('V2ray-Collector', Color(0xFFFBBF24)),
    ('Kingo VPN', Color(0xFFFB7185)),
    ('Multi-Proxy', Color(0xFFF97316)),
    ('V2RayAggregator', Color(0xFF22D3EE)),
    ('V2RayRoot', Color(0xFF60A5FA)),
    ('کانال‌های تلگرام', Color(0xFF2DD4BF)),
  ];

  @override
  Widget build(BuildContext context) {
    final fc = app.freeConfigs;
    final summary = fc.summary;
    return AppCard(
      padding: const EdgeInsets.all(16),
      borderColor: AppColors.accent.withValues(alpha: 0.25),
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
                    colors: [Color(0xFF0EA5E9), Color(0xFF6366F1)],
                  ),
                ),
                child: const Icon(
                  Icons.travel_explore_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'منابع رایگان یکپارچه',
                      style: TextStyle(
                        fontFamily: 'Vazirmatn',
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      fc.syncing
                          ? 'در حال دریافت و تست واقعی کانفیگ‌ها…'
                          : summary != null
                              ? '${summary.working} کانفیگ سالم از ${summary.sourcesOk} منبع ذخیره شده'
                              : 'همه داخل SV VPN دریافت و با تست واقعی فیلتر می‌شوند',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final (label, color) in _sources)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: color.withValues(alpha: 0.28)),
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      fontFamily: 'Vazirmatn',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => app.goTab(1),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary.withValues(alpha: 0.16),
                    foregroundColor: AppColors.primary,
                    minimumSize: const Size(0, 42),
                  ),
                  icon: const Icon(Icons.dns_rounded, size: 18),
                  label: const Text('سرورهای رایگان'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: fc.syncing
                    ? null
                    : () async {
                        final outcome = await fc.syncNow();
                        if (!context.mounted) return;
                        showAppSnack(
                          context,
                          outcome.message,
                          error: !outcome.success && !outcome.cancelled,
                        );
                      },
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                child: Text(fc.syncing ? 'در حال دریافت…' : 'بروزرسانی'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'منبع Amnezia یک نسخهٔ ذخیره‌شده از کانفیگ‌های عمومی WireGuard در فایل seed عمومی Amnezia است و آفلاین هم در دسترس است؛ کانفیگ‌های AmneziaWG نیازمند امکانات ویژهٔ sing-box-lx هستند و در صورت پشتیبانی وارد می‌شوند. بخش‌های بسته مثل Mask، Mami و Argo فقط از طریق کانفیگ یا اشتراک واقعی خودشان قابل استفاده‌اند و در SV VPN جعل نمی‌شوند. دریافت از منابع ممکن است به VPN یا تغییر شبکه نیاز داشته باشد.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11,
                  height: 1.7,
                ),
          ),
        ],
      ),
    );
  }
}

class _TorCard extends StatelessWidget {
  const _TorCard({
    required this.installed,
    required this.onOpen,
    required this.onGithub,
  });

  final bool installed;
  final VoidCallback onOpen;
  final VoidCallback onGithub;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0xFF2A2930), Color(0xFF1C1B1F)],
        ),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(17),
                  color: AppColors.primary.withValues(alpha: 0.14),
                  border: Border.all(color: AppColors.primary.withValues(alpha: 0.3)),
                ),
                child: const Icon(
                  Icons.privacy_tip_rounded,
                  color: AppColors.primary,
                  size: 27,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'تور (Tor)',
                          style: TextStyle(
                            fontFamily: 'Vazirmatn',
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        InfoBadge(
                          label: 'رایگان',
                          color: AppColors.primary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      installed ? 'Orbot نصب است' : 'Orbot نصب نیست',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              InfoBadge(
                label: installed ? 'آماده' : 'نیاز به نصب',
                color: installed ? AppColors.success : AppColors.warning,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            'تور رایگان است، کانفیگ نمیخواهد و ترافیک کل دستگاه را از شبکه تور عبور میدهد. در اندروید، Orbot (اپ رسمی تور) این کار را با VpnService انجام میدهد؛ SV VPN آن را باز و راهنمایی میکند.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.8),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onOpen,
                  icon: Icon(
                    installed ? Icons.open_in_new_rounded : Icons.download_rounded,
                    size: 19,
                  ),
                  label: Text(installed ? 'باز کردن Orbot' : 'نصب Orbot'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: onGithub,
                child: const Text('GitHub'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.tips_and_updates_outlined, size: 15, color: AppColors.muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'بعد از باز شدن Orbot، دکمه اتصال را داخل خودش بزن. وقتی Orbot وصل است، VPN دیگری را روشن نکن.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConfigServiceCard extends StatelessWidget {
  const _ConfigServiceCard({
    required this.icon,
    required this.color,
    required this.name,
    required this.description,
    required this.installed,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final Color color;
  final String name;
  final String description;
  final bool? installed;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    return AppCard(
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
                  color: color.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    fontFamily: 'Vazirmatn',
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              if (installed != null)
                InfoBadge(
                  label: installed! ? 'نصب است' : 'نصب نیست',
                  color: installed! ? AppColors.success : AppColors.muted,
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            description,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.75),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: onPrimary,
                style: FilledButton.styleFrom(
                  backgroundColor: color.withValues(alpha: 0.14),
                  foregroundColor: color,
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 17),
                label: Text(primaryLabel),
              ),
              if (secondaryLabel != null && onSecondary != null)
                OutlinedButton(
                  onPressed: onSecondary,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: Text(secondaryLabel!),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _WhyNote extends StatelessWidget {
  const _WhyNote();

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: AppColors.primary.withValues(alpha: 0.05),
      borderColor: AppColors.primary.withValues(alpha: 0.18),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.help_outline_rounded, color: AppColors.primary, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'داخل SV VPN چه چیزهایی واقعاً اجرا می‌شود؟',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'WARP، Psiphon، Tor، Geph، URnetwork و Lantern همه به‌صورت هستهٔ داخلی در همین برنامه اجرا می‌شوند؛ بدون نیاز به نصب اپ‌های جداگانه. URnetwork پس از پذیرش قوانین URnetwork حساب فوری می‌سازد (عبارت بازیابی را جای امن نگه دار) و کد هستهٔ آن با اعتبار «Original developer: mlmvpn» از MLM VPN سازگار شده است. Lantern از هستهٔ متن‌باز Radiance (GPL-3.0) استفاده می‌کند. Geph فقط روی arm64-v8a/armeabi-v7a و URnetwork و Lantern فقط روی arm64-v8a هستند. Outline/Shadowmere، Amnezia (WireGuard)، Mahsa NG و OpenRay منابع کانفیگ واقعی داخل برنامه‌اند. Argo، Mask و Mami متن‌باز نیستند؛ لینک‌ها و اشتراک‌های واقعی‌شان با sing-box داخل SV VPN کار می‌کنند. SV VPN هیچ سرور یا کانفیگ جعلی نمی‌سازد.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.8),
          ),
        ],
      ),
    );
  }
}
