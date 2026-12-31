import 'package:flutter/material.dart';

import '../app_info.dart';
import '../services/native_bridge.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/screen_header.dart';

enum _Status { included, partial, unavailable }

class _CatalogEntry {
  const _CatalogEntry({
    required this.title,
    required this.detail,
    required this.status,
    required this.icon,
    required this.colors,
  });

  final String title;
  final String detail;
  final _Status status;
  final IconData icon;
  final List<Color> colors;
}

class _CatalogSection {
  const _CatalogSection(this.title, this.subtitle, this.entries);

  final String title;
  final String subtitle;
  final List<_CatalogEntry> entries;
}

const List<_CatalogSection> _catalog = [
  _CatalogSection(
    'موتورهای اتصال',
    'وضعیت واقعی هر موتور MLM VPN در SV VPN',
    [
      _CatalogEntry(
        title: 'sing-box (V2Ray/Xray و پروتکل‌های مدرن)',
        detail:
            'هستهٔ sing-box lx 1.14.6-lx.43 با VLESS، VMess، Trojan، Shadowsocks، Hysteria2، TUIC، WireGuard، AmneziaWG، REALITY، TLS، WebSocket، gRPC و XHTTP؛ اشتراک‌ها، تست دسته‌ای و پینگ واقعی پروکسی.',
        status: _Status.included,
        icon: Icons.shield_rounded,
        colors: [Color(0xFF3949AB), Color(0xFF5C6BC0)],
      ),
      _CatalogEntry(
        title: 'OpenVPN',
        detail:
            'کلاینت OpenVPN (ics-openvpn) با ایمپورت فایل .ovpn و اتصال واقعی؛ پروتکل‌های TCP/UDP و گواهی‌ها.',
        status: _Status.included,
        icon: Icons.vpn_key_rounded,
        colors: [Color(0xFF7B1FA2), Color(0xFF9C27B0)],
      ),
      _CatalogEntry(
        title: 'WARP / MASQUE / WireGuard / WARP-in-WARP',
        detail:
            'هستهٔ Aether 2.5.0 با پروتکل‌های masque، wg و gool؛ نردبان حامل‌های HTTP/3، HTTP/2، HTTP/2+تکه‌تکه و HTTP/2 نیمه‌پایتون؛ فیلتر کشور خروج (AETHER_EXIT_LOC)، NAT64، ECH، پروفایل Noize، Peer اجباری و اسکن‌های turbo تا ironclad. همه در «تنظیمات موتورها».',
        status: _Status.included,
        icon: Icons.cloud_rounded,
        colors: [Color(0xFFF6821F), Color(0xFFEA6A12)],
      ),
      _CatalogEntry(
        title: 'FLUX (کانفیگ رایگان تطبیقی)',
        detail:
            'دریافت واقعی از منابع عمومی (Outline/Shadowmere، Amnezia WireGuard، Mahsa NG، OpenRay، تجمیع‌کننده‌های V2Ray و کانال‌های عمومی تلگرام)، تست واقعی هر کاندید از داخل پروکسی و ذخیرهٔ سالم‌ها. این پیاده‌سازی SV است، نه کد یا سرورهای اختصاصی MLM.',
        status: _Status.included,
        icon: Icons.auto_awesome_rounded,
        colors: [Color(0xFF1E88E5), Color(0xFF9C27B0)],
      ),
      _CatalogEntry(
        title: 'Amnezia (AmneziaWG / WireGuard)',
        detail:
            'کانفیگ‌های عمومی Amnezia WireGuard/AmneziaWG به‌صورت منبع واقعی FLUX (شامل اسنپ‌شات آفلاین) و اجرای آن‌ها با هستهٔ sing-box lx.',
        status: _Status.included,
        icon: Icons.layers_rounded,
        colors: [Color(0xFF00897B), Color(0xFF26A69A)],
      ),
      _CatalogEntry(
        title: 'Psiphon (سایفون توربو)',
        detail:
            'هستهٔ رسمی psiphon-tunnel-core در Aether 2.5.0 حالت only با نردبان CDN → مستقیم → همهٔ پروتکل‌ها و کاوش واقعی داده.',
        status: _Status.included,
        icon: Icons.vpn_lock_rounded,
        colors: [Color(0xFFE5533D), Color(0xFFC93A2B)],
      ),
      _CatalogEntry(
        title: 'Tor (Arti) + مدیریت پل',
        detail:
            'هستهٔ Arti با lyrebird داخلی؛ انتخاب کشور BridgeDB، حالت خودکار/بدون پل/پل دستی، خطوط obfs4 و زمان‌بندی مسیرها. اتصال‌کنندهٔ snowflake در این بسته نیست.',
        status: _Status.partial,
        icon: Icons.privacy_tip_rounded,
        colors: [Color(0xFF6B3FA0), Color(0xFFB388FF)],
      ),
      _CatalogEntry(
        title: 'Geph 5',
        detail:
            'کتابخانهٔ رسمی و بدون تغییر libgeph.so 5.9.5؛ فقط arm64-v8a و armeabi-v7a. ساخت حساب رایگان با حل پازل روی خود گوشی.',
        status: _Status.included,
        icon: Icons.blur_on_rounded,
        colors: [Color(0xFF2B2B33), Color(0xFF141418)],
      ),
      _CatalogEntry(
        title: 'URnetwork',
        detail:
            'SDK رسمی URnetwork (MPL-2.0) با ساخت حساب فوری پس از پذیرش قوانین و نمایش/بازیابی عبارت بازیابی؛ فقط arm64-v8a.',
        status: _Status.included,
        icon: Icons.hub_rounded,
        colors: [Color(0xFF3949AB), Color(0xFF5C6BC0)],
      ),
      _CatalogEntry(
        title: 'Lantern (Radiance)',
        detail:
            'هستهٔ متن‌باز Radiance (GPL-3.0) با ساخت حساب رایگان فوری در خود هسته؛ فقط arm64-v8a.',
        status: _Status.included,
        icon: Icons.wb_twilight_rounded,
        colors: [Color(0xFF0E9FD8), Color(0xFF38B6E8)],
      ),
      _CatalogEntry(
        title: 'Outline / Shadowmere و کانفیگ‌های عمومی',
        detail:
            'کلیدهای Outline/Shadowsocks از Shadowmere (API زنده + اسنپ‌شات آفلاین) و منابع عمومی Mahsa NG، OpenRay و تجمیع‌کننده‌های V2Ray از طریق FLUX.',
        status: _Status.included,
        icon: Icons.public_rounded,
        colors: [Color(0xFF2E7D32), Color(0xFF43A047)],
      ),
      _CatalogEntry(
        title: 'FENIX (Firefox VPN)',
        detail:
            'نیازمند حساب‌های شخصی Firefox و ادغام اختصاصی FENIX است که کد/کلیدهای آن در مخزن عمومی MLM موجود نیست و در SV VPN پیاده نشده.',
        status: _Status.unavailable,
        icon: Icons.fireplace_rounded,
        colors: [Color(0xFF4527A0), Color(0xFF673AB7)],
      ),
      _CatalogEntry(
        title: 'Proton VPN / Windscribe (حساب شخصی)',
        detail:
            'سرورهای رایگان این سرویس‌ها فقط با حساب شخصی و API اختصاصی خودشان کار می‌کنند؛ SV VPN ادغام حساب آن‌ها را ندارد. اگر کانفیگ سازگار sing-box داشته باشی می‌توانی به‌صورت دستی اضافه کنی.',
        status: _Status.unavailable,
        icon: Icons.cloud_off_rounded,
        colors: [Color(0xFF37474F), Color(0xFF546E7A)],
      ),
      _CatalogEntry(
        title: 'Gereh (پیام‌رسان بدون سرور)',
        detail:
            'نیازمند هستهٔ Rust گره، رله‌های MLM و فورک تلگرام اندروید است؛ این بخش در SV VPN وجود ندارد و کد/باینری‌های آمادهٔ آن در دسترس نیست.',
        status: _Status.unavailable,
        icon: Icons.chat_bubble_outline_rounded,
        colors: [Color(0xFF00838F), Color(0xFF00ACC1)],
      ),
      _CatalogEntry(
        title: 'GitHub Tunnel / Cloud panel / Config Studio / Telegram Proxy',
        detail:
            'این قابلیت‌ها به حساب GitHub یا Cloudflare خود کاربر، Worker/Apps Script اختصاصی و آدرس‌ها/کلیدهای سرور MLM نیاز دارند که در مخزن عمومی با جای‌نگهدار مخفی شده‌اند؛ SV VPN آن‌ها را جعل نمی‌کند.',
        status: _Status.unavailable,
        icon: Icons.cloud_queue_rounded,
        colors: [Color(0xFF455A64), Color(0xFF607D8B)],
      ),
      _CatalogEntry(
        title: 'MAE (خروج‌های خارجی خودکار با حساب Cloudflare)',
        detail:
            'MAE برای ساخت خروج خارجی روی حساب Cloudflare خود کاربر و کدهای Worker مخفی به حساب/کلید نیاز دارد. بخش مسیریابی ایستا (تقسیم برنامه‌ها و مسیریابی هوشمند) در SV پیاده شده ولی ساخت خودکار خروج خارجی نه.',
        status: _Status.unavailable,
        icon: Icons.alt_route_rounded,
        colors: [Color(0xFFEF6C00), Color(0xFFFB8C00)],
      ),
    ],
  ),
  _CatalogSection(
    'ابزارها و محیط کاربری',
    'هرچه واقعاً قابل پیاده‌سازی بود اضافه شد؛ بقیه صادقانه ناموجود علامت خورده‌اند',
    [
      _CatalogEntry(
        title: 'رادار اینترنت (MLM Scout)',
        detail:
            'آزمایش واقعی روش‌ها روی خط فعلی، رتبه‌بندی و انتخاب بهترین روش؛ در صفحهٔ اصلی.',
        status: _Status.included,
        icon: Icons.radar_rounded,
        colors: [Color(0xFF4F46E5), Color(0xFF22D3EE)],
      ),
      _CatalogEntry(
        title: 'مسیریابی هوشمند ایران و تقسیم برنامه‌ها',
        detail:
            'قوانین واقعی sing-box: bypass ایران (geoip/geosite-ir)، LAN، DNS سفارشی، IPv4/IPv6، مسدودسازی تبلیغات/QUIC، BitTorrent مستقیم، لیست‌های دامنه/ساب‌نت، انتخاب برنامه‌های bypass/proxy/block از فهرست واقعی برنامه‌های نصب‌شده و پشتیبان‌گیری/بازگردانی JSON.',
        status: _Status.included,
        icon: Icons.hub_rounded,
        colors: [Color(0xFF3949AB), Color(0xFF7986CB)],
      ),
      _CatalogEntry(
        title: 'دکتر کلودفلر و اسکن IP تمیز',
        detail:
            'اندازه‌گیری واقعی DNS، TCP و TLS با بررسی گواهی روی اهداف Cloudflare/Google و اسکن واقعی محدودهٔ IPv4 (تا /24)؛ اعداد اندازه‌گیری‌نشده «—» نمایش داده می‌شوند. اسکنر دو مرحله‌ای MLM نیست.',
        status: _Status.partial,
        icon: Icons.health_and_safety_rounded,
        colors: [Color(0xFF1565C0), Color(0xFF42A5F5)],
      ),
      _CatalogEntry(
        title: 'Game Booster و رقابت DNS',
        detail:
            'پینگ واقعی TCP به سرورهای واقعی بازی‌ها، رقابت واقعی UDP DNS روی لیست DNS گیمینگ/بایپس/بین‌المللی MLM و اعمال DNS برنده روی sing-box. جریان شلوغی/آمار جمعی، DNS ضدتحریم تفکیک‌شده و پینگ شناور روی بازی در این نسخه نیست.',
        status: _Status.partial,
        icon: Icons.sports_esports_rounded,
        colors: [Color(0xFF6A1B9A), Color(0xFFAB47BC)],
      ),
      _CatalogEntry(
        title: 'اتصال سریع (Quick Connect)',
        detail:
            'تست واقعی همهٔ کانفیگ‌ها از طریق پروکسی، انتخاب سریع‌ترین سالم، و در صورت نبود مسیر، دریافت FLUX و سپس هسته‌های داخلی. از استخر سرورهای خصوصی MLM استفاده نمی‌کند چون آدرس‌هایش مخفی شده‌اند.',
        status: _Status.included,
        icon: Icons.bolt_rounded,
        colors: [Color(0xFF00695C), Color(0xFF26A69A)],
      ),
      _CatalogEntry(
        title: 'تنظیمات کامل موتورها',
        detail:
            'گزینه‌های Aether/WARP (پروتکل، اسکن، IP، حامل، ECH، تکه‌تکه‌سازی، Noize، Keepalive/Stale، Validate/Reconnect، فیلتر کشور خروج، Peer، NAT64) و Tor (کشور، حالت/خطوط پل، مهلت‌ها) با ذخیره‌سازی و اعمال واقعی در اتصال بعدی.',
        status: _Status.included,
        icon: Icons.tune_rounded,
        colors: [Color(0xFFF6821F), Color(0xFFFFB74D)],
      ),
      _CatalogEntry(
        title: 'SNI ضدفیلتر و ECH',
        detail:
            'ECH (auto یا ECHConfigList) و تکه‌تکه‌سازی ClientHello در HTTP/2 در موتور Aether در دسترس‌اند. پروفایل MITM/گواهی روی دستگاه و دامنه‌فرونتینگ بدون سرور MLM (که کلید/اندپوینت مخفی دارد) پیاده نشده.',
        status: _Status.partial,
        icon: Icons.security_rounded,
        colors: [Color(0xFF283593), Color(0xFF5C6BC0)],
      ),
      _CatalogEntry(
        title: 'اشتراک‌گذاری شبکهٔ محلی (LAN)',
        detail:
            'پلاگین sing_box 1.1.1 اندروید امکان ساخت پروکسی محلی/هات‌اسپات و لینک PAC را در اختیار برنامه نمی‌گذارد؛ این قابلیت در SV VPN موجود نیست.',
        status: _Status.unavailable,
        icon: Icons.wifi_tethering_rounded,
        colors: [Color(0xFF455A64), Color(0xFF607D8B)],
      ),
      _CatalogEntry(
        title: 'فروشگاه موتورها، ابزارک صفحهٔ اصلی و Widget Studio',
        detail:
            'MLM یک استور امضاشدهٔ موتورها و ابزارک‌های صفحهٔ اصلی دارد؛ SV VPN فقط دکمهٔ تنظیمات سریع اندروید را دارد و استور/ابزارک/Widget Studio ندارد.',
        status: _Status.unavailable,
        icon: Icons.widgets_rounded,
        colors: [Color(0xFF37474F), Color(0xFF78909C)],
      ),
      _CatalogEntry(
        title: 'کانفیگ‌های ایرانی اختصاصی MLM',
        detail:
            'کانفیگ‌ها/سرورهای ایرانی داخل MLM عمومی نیستند و در SV VPN کانفیگ اختصاصی جعل نمی‌شود؛ به‌جای آن FLUX منابع عمومی واقعی را می‌گیرد و می‌توانی کانفیگ خودت را هم اضافه کنی.',
        status: _Status.unavailable,
        icon: Icons.flag_outlined,
        colors: [Color(0xFF2E7D32), Color(0xFF66BB6A)],
      ),
      _CatalogEntry(
        title: 'پشتیبان‌گیری و بازگردانی تنظیمات',
        detail:
            'در «مسیریابی هوشمند» می‌توانی قوانین مسیریابی و تنظیمات موتورها را به‌صورت JSON پشتیبان بگیر و بازگردانی کنی.',
        status: _Status.included,
        icon: Icons.backup_rounded,
        colors: [Color(0xFF00695C), Color(0xFF4DB6AC)],
      ),
    ],
  ),
];

/// Honest parity inventory of MLM VPN's engines and tools. Each entry states
/// what is genuinely inside SV VPN and why an unavailable item is absent; no
/// fake buttons or pretend connections.
class EngineCatalogScreen extends StatelessWidget {
  const EngineCatalogScreen({super.key});

  Widget _statusChip(_Status status) {
    final (label, color) = switch (status) {
      _Status.included => ('دارد', AppColors.success),
      _Status.partial => ('نسبی / جایگزین واقعی', AppColors.warning),
      _Status.unavailable => ('ندارد', AppColors.muted),
    };
    return InfoBadge(label: label, color: color, icon: null);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: PageBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: [
              SubScreenHeader(
                title: 'موتورها و قابلیت‌های MLM VPN',
                subtitle: 'فهرست صادقانهٔ آنچه SV VPN دارد و ندارد',
                trailing: IconButton(
                  tooltip: 'مخزن MLM VPN',
                  onPressed: () =>
                      NativeBridge.openUrl(kMlmVpnRepoUrl),
                  icon: const Icon(Icons.open_in_new_rounded),
                ),
              ),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'هدف SV VPN این است که هر چیزی از MLM VPN که واقعاً با کد متن‌باز و سرویس‌های رایگان قابل ساختن است را داشته باشد. مخزن عمومی MLM VPN آدرس‌ها، کلیدها و رله‌های سرورهای خودش را با جای‌نگهدار مخفی کرده و فایل‌های ازپیش‌ساخته (‎.so/.aar/.dat‎) را شامل نمی‌شود؛ بسیاری از قابلیت‌ها هم به حساب شخصی کاربر در Cloudflare/GitHub/Firefox/Proton وابسته‌اند. به‌جای دکمهٔ تزئینی یا اتصال جعلی، وضعیت واقعی هر مورد اینجا نوشته شده است.\n\nاعتبار پروژهٔ اصلی: Original developer: mlmvpn — https://github.com/mlmvpn — https://github.com/mlmvpn/mlmvpn_android (GPL-3.0)',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            height: 1.8,
                          ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        InfoBadge(
                          label: 'دارد',
                          color: AppColors.success,
                        ),
                        InfoBadge(
                          label: 'نسبی / جایگزین واقعی',
                          color: AppColors.warning,
                        ),
                        InfoBadge(
                          label: 'ندارد',
                          color: AppColors.muted,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              for (final section in _catalog) ...[
                const SizedBox(height: 12),
                SectionTitle(section.title, subtitle: section.subtitle),
                for (final entry in section.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      padding: const EdgeInsets.all(13),
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(colors: entry.colors),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  entry.icon,
                                  color: Colors.white,
                                  size: 19,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  entry.title,
                                  style: const TextStyle(
                                    fontFamily: 'Vazirmatn',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              _statusChip(entry.status),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            entry.detail,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(height: 1.8),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 6),
              Text(
                'SV VPN $kAppVersionName — GPL-3.0 — بر پایهٔ ایده‌ها و رابط کاربری MLM VPN؛ Original developer: mlmvpn.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontSize: 10.5,
                      height: 1.7,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
