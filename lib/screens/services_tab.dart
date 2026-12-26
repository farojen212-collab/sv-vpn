import 'package:flutter/material.dart';

import '../app_state.dart';
import '../services/native_bridge.dart';
import '../theme.dart';
import '../widgets/common.dart';

class _ServiceApp {
  const _ServiceApp({
    required this.name,
    required this.package,
    required this.description,
    required this.icon,
    required this.color,
    this.altPackage,
    this.storePackage,
  });

  final String name;
  final String package;
  final String? altPackage;
  final String? storePackage;
  final String description;
  final IconData icon;
  final Color color;
}

const _officialApps = <_ServiceApp>[
  _ServiceApp(
    name: 'Lantern (لانترن)',
    package: 'org.getlantern.lantern',
    description:
        'شبکه لانترن با اتصال ساده؛ نسخه رایگان و پریمیوم طبق سیاست خود اپ رسمی.',
    icon: Icons.wb_twilight_rounded,
    color: Color(0xFFF97316),
  ),
  _ServiceApp(
    name: 'Psiphon (سایفون)',
    package: 'com.psiphon3',
    altPackage: 'com.psiphon3.subscription',
    storePackage: 'com.psiphon3.subscription',
    description:
        'شبکه رایگان سایفون با سرورهای متنوع و هوشمند؛ اتصال از داخل اپ رسمی انجام میشود.',
    icon: Icons.vpn_lock_rounded,
    color: AppColors.primary,
  ),
  _ServiceApp(
    name: 'Geph (گف)',
    package: 'io.geph.android',
    description:
        'اپ رسمی Geph با شبکه مخصوص خودش؛ برای استفاده باید اپ رسمی نصب و باز شود.',
    icon: Icons.blur_on_rounded,
    color: AppColors.accent,
  ),
  _ServiceApp(
    name: 'Outline (اوتلاین)',
    package: 'org.outline.android.client',
    description:
        'کلاینت رسمی Outline؛ کلید ss:// را میتوانی همینجا در تب «سرورها» هم وارد و وصل کنی.',
    icon: Icons.layers_rounded,
    color: Color(0xFF38BDF8),
  ),
];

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
    if (tab == 3 && _lastTab != 3) _refreshInstalled();
    _lastTab = tab;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshInstalled();
  }

  Future<void> _refreshInstalled() async {
    final packages = <String>{
      _orbotPackage,
      _argoPackage,
      for (final a in _officialApps) ...[a.package, if (a.altPackage != null) a.altPackage!],
    };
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

  bool _isInstalled(_ServiceApp app) =>
      (_installed[app.package] ?? false) ||
      (app.altPackage != null && (_installed[app.altPackage!] ?? false));

  Future<void> _openService(_ServiceApp app) async {
    final result = await NativeBridge.openApp(
      package: app.package,
      altPackage: app.altPackage,
      fallbackPackage: app.storePackage ?? app.package,
    );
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
              title: 'تور و سرویسهای رسمی',
              subtitle: 'Tor، Lantern، Psiphon، Geph، Outline، Argo و بیشتر',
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
            _TorCard(
              installed: orbotInstalled,
              onOpen: _openOrbot,
              onGithub: () => _openUrl(
                'https://github.com/guardianproject/orbot/releases/latest',
              ),
            ),
            const SizedBox(height: 22),
            const SectionTitle(
              'اپهای رسمی رایگان',
              subtitle:
                  'این سرویسها شبکه رایگان خودشان را فقط از طریق اپ رسمی میدهند؛ SV VPN اپ رسمی را باز میکند.',
            ),
            for (final app in _officialApps) ...[
              _OfficialAppCard(
                app: app,
                installed: _isInstalled(app),
                onOpen: () => _openService(app),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 12),
            const SectionTitle(
              'کانفیگمحور: Argo، Mask و Mami',
              subtitle:
                  'لینک یا اشتراک این سرویسها را در تب «سرورها» وارد کن تا با هسته sing-box وصل شوند.',
            ),
            _ConfigServiceCard(
              icon: Icons.explore_rounded,
              color: AppColors.cyan,
              name: 'Argo VPN (ارگو)',
              description:
                  'اپ ارگو کانفیگهای VLESS/VMess (از جمله تونلهای Argo/Cloudflare) ارائه میدهد. کانفیگ یا اشتراکش را در تب سرورها import کن، یا اپ رسمیاش را باز کن.',
              installed: argoInstalled,
              primaryLabel: argoInstalled ? 'باز کردن اپ رسمی' : 'نصب اپ رسمی از گوگلپلی',
              onPrimary: () => _openService(
                const _ServiceApp(
                  name: 'Argo VPN',
                  package: _argoPackage,
                  description: '',
                  icon: Icons.explore_rounded,
                  color: AppColors.cyan,
                ),
              ),
              secondaryLabel: 'جستوجوی Argo در گوگلپلی',
              onSecondary: () => _openPlaySearch('Argo VPN'),
            ),
            const SizedBox(height: 10),
            _ConfigServiceCard(
              icon: Icons.masks_rounded,
              color: AppColors.accent,
              name: 'Mask VPN (ماسک)',
              description:
                  'سرویس ماسک معمولاً کانفیگ V2Ray/VLESS/VMess یا لینک اشتراک میدهد. لینک یا اشتراک آن را در تب «سرورها» اضافه کن تا واقعاً از داخل SV VPN وصل شود.',
              installed: null,
              primaryLabel: 'جستوجوی Mask VPN در گوگلپلی',
              onPrimary: () => _openPlaySearch('Mask VPN'),
            ),
            const SizedBox(height: 10),
            _ConfigServiceCard(
              icon: Icons.favorite_rounded,
              color: Color(0xFFFB7185),
              name: 'Mami VPN (مامی)',
              description:
                  'اگر کانفیگ یا لینک اشتراک Mami را داری (vless://، vmess://، trojan:// یا لینک ساب)، آن را در تب «سرورها» وارد کن. در غیر این صورت اپ رسمیاش را از منابع رسمی دریافت کن.',
              installed: null,
              primaryLabel: 'جستوجوی Mami VPN در گوگلپلی',
              onPrimary: () => _openPlaySearch('Mami VPN'),
            ),
            const SizedBox(height: 18),
            const _WhyNote(),
          ],
        ),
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
          colors: [Color(0xFF123247), Color(0xFF0C1428)],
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

class _OfficialAppCard extends StatelessWidget {
  const _OfficialAppCard({
    required this.app,
    required this.installed,
    required this.onOpen,
  });

  final _ServiceApp app;
  final bool installed;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: app.color.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(app.icon, color: app.color, size: 24),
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
                        app.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Vazirmatn',
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InfoBadge(
                      label: installed ? 'نصب است' : 'نصب نیست',
                      color: installed ? AppColors.success : AppColors.muted,
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  app.description,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: onOpen,
                    style: FilledButton.styleFrom(
                      backgroundColor: app.color.withValues(alpha: 0.14),
                      foregroundColor: app.color,
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    icon: Icon(
                      installed ? Icons.open_in_new_rounded : Icons.download_rounded,
                      size: 17,
                    ),
                    label: Text(installed ? 'باز کردن' : 'نصب از گوگلپلی'),
                  ),
                ),
              ],
            ),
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
              Text(
                'چرا Lantern، Psiphon و Geph داخل خود SV VPN نیستند؟',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'شبکه رایگان این سرویسها متعلق به خودشان است و فقط از طریق اپ رسمی یا کلید اختصاصی خودشان در دسترس است. SV VPN برای آنها میانبر رسمی گذاشته تا اتصال واقعی و قانونی باشد، و برای کانفیگهای V2Ray/Outline/Argo/Mask/Mami هسته واقعی sing-box را داخل خودش اجرا میکند.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.8),
          ),
        ],
      ),
    );
  }
}
