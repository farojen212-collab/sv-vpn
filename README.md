# SV VPN

**SV VPN — free VPN client for Android (Flutter)** with a Persian RTL interface, built-in
free cores (Cloudflare WARP, Psiphon, Tor, Geph 5, URnetwork, Lantern), sing-box/OpenVPN
support, and real public config sources (Outline/Shadowmere, Amnezia WireGuard, Mahsa NG,
OpenRay, V2Ray aggregators).
Download the single universal APK from [GitHub Releases](https://github.com/farojen212-collab/sv-vpn/releases/latest).

اپلیکیشن اندروید (Flutter) برای اتصال واقعی VPN با رابط فارسی و راست‌به‌چپ، هسته‌های
داخلی رایگان و منابع کانفیگ عمومی. همهٔ اتصال‌ها واقعی‌اند و هیچ سرور یا کانفیگ جعلی در
برنامه ساخته نمی‌شود.

> **اعتبار و مجوز:** رابط کاربری SV VPN و «رادار اینترنت» آن با الهام و اقتباس از پروژهٔ
> GPL-3.0 [MLM VPN](https://github.com/mlmvpn/mlmvpn_android) (از جمله MLM Scout) بازطراحی
> شده و پل‌های Geph، URnetwork و Lantern و همچنین برخی تصاویر برنامه (آیکون‌های سایفون،
> رادار/Scout، Flux، Mae، Doctor و MLM AI در `assets/images/mlm/`) از آن اقتباس شده‌اند.
> طبق شرط اعتبار پروژهٔ MLM VPN: **Original developer: mlmvpn** —
> <https://github.com/mlmvpn> — <https://github.com/mlmvpn/mlmvpn_android>

## قابلیت‌ها

- **رابط کاربری بازطراحی‌شده (جدید در ۱.۵.۰؛ محیط تازه در ۱.۷.۰؛ ظاهر MLM در ۱.۷.۱)**:
  صفحهٔ اصلی با کارت اصلی اتصال و دکمهٔ دایره‌ای، شبکهٔ آیکون‌های رنگی با صفحه‌بندی،
  جست‌وجوی سریع سرویس‌ها/ابزارها و نوار ناوبری شناور. در ۱.۷.۰ پس‌زمینهٔ زندهٔ نورهای
  شناور، کارت‌های شیشه‌ای، دکمه‌ها و نوار ناوبری شیشه‌ای رنگی و کارت ورود سریع به «رادار
  اینترنت» اضافه شد. در ۱.۷.۱ پالت Material 3 Google Dark (`#0F0F0F`/`#1C1B1F`/`#2A2930`
  با آبی `#8AB4F8`، سبز `#81C995`، خطا `#CF6679`)، کارت اصلی تیرهٔ گوشه‌گرد با دکمهٔ
  آبی، کاشی‌های مربعی ۴ستونه با تصاویر برنامهٔ MLM (سایفون، رادار/Scout، Flux، Mae،
  Doctor و MLM AI) و نوار ناوبری قرصی با کاشی روشنِ انتخاب‌شده پیاده شد. طراحی و تصاویر
  با الهام/اقتباس از MLM VPN (GPL-3.0، Original developer: mlmvpn) هستند؛ اعتبار سازندهٔ
  اصلی در برنامه و مجوزها آمده است.
- **رادار اینترنت (جدید در ۱.۷.۰)**: تشخیص واقعی نوع خط (Wi‑Fi/دیتا، اپراتور، IPv4/IPv6،
  UDP، DNS دستکاری‌شده، فیلتر نام سایت/SNI، DoH، HTTPS) و بررسی واقعی روش‌ها — WARP،
  Psiphon، sing-box (سرور فعال)، OpenVPN (پروفایل فعال)، URnetwork، Lantern، Geph و Tor —
  روی همین شبکه. پیش از هر بررسی، با تأیید صریح کاربر VPN خود برنامه موقتاً خاموش
  می‌شود تا نتیجه به شبکهٔ اصلی گره بخورد و پس از پایان خودکار برمی‌گردد. برای هر روش
  تأخیر، پایداری، سرعت، کشور خروج و دلیل ضعیف‌بودن/کارنکردن اندازه‌گیری و امتیازدهی
  می‌شود؛ «بهترین انتخاب برای اینترنت شما» فقط از میان تونل‌های کامل و سالم انتخاب
  می‌شود. حداکثر ۵ بررسی اخیر ذخیره و به همان شبکه (Wi‑Fi/اپراتور) گره می‌خورد؛ بررسی
  نیمه‌کاره قابل ادامه است. عدد اندازه‌گیری‌نشده همیشه «—» است نه صفر و نتیجهٔ نامشخص
  صادقانه «نامشخص» می‌ماند. روش سایفون با برچسب «سایفون توربو» و همان هستهٔ واقعی
  بررسی می‌شود. با الهام و اقتباس از MLM Scout در MLM VPN (GPL-3.0 —
  Original developer: mlmvpn — <https://github.com/mlmvpn/mlmvpn_android>).
- **تکمیل موتورها و محیط کاربری (جدید در ۱.۸.۰؛ با الهام از MLM VPN — Original developer: mlmvpn — <https://github.com/mlmvpn/mlmvpn_android>)**:
  - **تنظیمات موتورها**: صفحهٔ کامل گزینه‌های Aether/WARP (پروتکل masque/wg/gool، اسکن turbo تا ironclad، IPv4/IPv6، حامل خودکار/h3/h2،
    ECH، تکه‌تکه‌سازی ClientHello، Noize، Keepalive/Stale، Validate/Reconnect، اتصال سریع مجدد، فیلتر کشور خروج، Peer/WG-Peer و NAT64)
    و Tor (کشور خروج، حالت پل خودکار/بدون پل/دستی، خطوط پل و مهلت‌های مستقیم/توقف/پل). مقادیر در `sv_engine_options_v1` ذخیره و در
    اتصال بعدی به‌صورت واقعی به‌عنوان متغیرهای محیطی `AETHER_*` به هستهٔ Aether داده می‌شوند؛ پشتیبان‌گیری/بازگردانی JSON هم دارد.
  - **مسیریابی هوشمند و تقسیم برنامه‌ها**: قوانین واقعی sing-box lx برای bypass ایران (geoip/geosite-ir) و LAN، DNS سفارشی،
    IPv4/IPv6، مسدودسازی تبلیغات/QUIC، BitTorrent مستقیم، لیست دامنه/ساب‌نت و انتخاب برنامه‌های bypass/proxy/block از فهرست واقعی
    برنامه‌های نصب‌شدهٔ گوشی. پشتیبان JSON شامل قوانین مسیریابی و تنظیمات موتورهاست.
  - **FLUX**: صفحهٔ کامل کانفیگ رایگان تطبیقی (که پیش‌تر «کانفیگ رایگان» بود) با وضعیت/پیشرفت زنده، خلاصهٔ منابع، مدیریت کانال‌های
    عمومی تلگرام، بروزرسانی خودکار روزانه، پاک‌سازی، اتصال مستقیم به هر کانفیگ سالم و تست واقعی HTTP از داخل پروکسی.
  - **اتصال سریع**: اگر VPN فعال باشد قطعش می‌کند؛ وگرنه همهٔ کانفیگ‌های ذخیره‌شده را با `pingServers` (HTTP واقعی از داخل پروکسی)
    می‌سنجد و به سریع‌ترین کانفیگ سالم وصل می‌شود. اگر کانفیگی نباشد یا هیچ‌کدام جواب ندهد، یک بار FLUX را واقعاً همگام می‌کند و در
    نهایت هسته‌های داخلی در دسترس (WARP، سایفون توربو، Lantern، URnetwork، Geph، Tor) را به‌ترتیب امتحان می‌کند؛ گزارش زندهٔ
    هر مرحله نمایش داده می‌شود و نتیجهٔ ناموفق صادقانه است.
  - **دکتر کلودفلر و اسکن IP تمیز**: اندازه‌گیری واقعی DNS، TCP و TLS با بررسی گواهی (SNI) روی اهداف Cloudflare/Google و هدف دلخواه،
    سه دور با loss/jitter/min/avg/max و نمایش «—» برای هر عدد اندازه‌گیری‌نشده؛ اسکن واقعی TCP+TLS محدودهٔ IPv4 (‎/24‎ تا ‎/32‎ یا سه بخشی،
    حداکثر ۲۵۶ آدرس) با لغو، مرتب‌سازی بر اساس مجموع TCP+TLS و کپی/اشتراک‌گذاری نتیجه.
  - **بوستر بازی و رقابت DNS**: پایگاه‌دادهٔ واقعی ۱۵ بازی (سرورهای ME/EU/AS) و ۱۷ DNS گیمینگ ایران/بایپس ایران/بین‌المللی
    (پورت‌شده از `GameDatabase`/`GameDnsList` در MLM VPN با اعتبار mlmvpn)، پینگ واقعی TCP به سرورهای بازی، رقابت واقعی UDP DNS
    با بسته‌های RFC 1035 و امکان اعمال DNS برنده روی sing-box.
  - **کاتالوگ صادقانهٔ موتورها و قابلیت‌های MLM VPN**: صفحه‌ای که وضعیت واقعی هر موتور/ابزار MLM را با برچسب «دارد / نسبی / ندارد»
    و دلیل روشن نشان می‌دهد. Gereh، FENIX، Proton/Windscribe، Cloud panel، Config Studio، GitHub Tunnel، Telegram Proxy، MAE
    (ساخت خودکار خروج خارجی)، استور موتورها/ابزارک و LAN sharing در این نسخه نیستند چون کد/کلید/زیرساخت آن‌ها در مخزن عمومی MLM
    موجود نیست یا به حساب شخصی کاربر وابسته‌اند؛ به‌جای دکمهٔ تزئینی یا اتصال جعلی، صادقانه توضیح داده شده است.
- **هسته‌های داخلی رایگان**: WARP (کلودفلر، MASQUE/HTTP3 از Aether v2.5.0)،
  **سایفون توربو** (`psiphon-tunnel-core`)، Tor (Arti + پل‌های lyrebird)، **Geph 5**،
  **URnetwork (جدید در ۱.۶.۰)** و **Lantern (جدید در ۱.۶.۰)** همه داخل خود برنامه اجرا
  می‌شوند و بدون کانفیگ، ترافیک کل دستگاه را از شبکه‌های رایگانشان عبور می‌دهند. از
  ۱.۷.۱ هیچ هسته‌ای فقط با بالا آمدن پردازه «متصل» اعلام نمی‌شود: هر هسته باید علاوه بر
  مراحل راه‌اندازی، پاسخ SOCKS5 و عبور واقعی داده از پروکسی داخلی (HTTP 204 یا اتصال
  TCP آزمایشی) را هم تأیید کند؛ در غیر این صورت خطای صادقانه نمایش داده می‌شود.
  - **WARP (۱.۷.۱)**: نردبان حامل‌ها به‌ترتیب HTTP/3، HTTP/2، HTTP/2 با تکه‌تکه‌سازی TLS و
    HTTP/2 نیمه‌پایتون را امتحان می‌کند، حامل موفق را برای همان شبکه/پروتکل به خاطر
    می‌سپارد و گزینه‌های پروتکل (masque/wg/gool)، اسکن (turbo/balanced/thorough/verified/
    ironclad) و IP (v4/v6/both) را به Aether می‌دهد.
  - **سایفون توربو (۱.۷.۱)**: هستهٔ رسمی `psiphon-tunnel-core` داخل Aether 2.5.0 با
    حالت `only`؛ سه روش CDN، مستقیم و همهٔ پروتکل‌ها را به‌ترتیب امتحان می‌کند، روش موفق
    را به خاطر می‌سپارد و فقط پس از عبور داده از پروکسی «متصل» اعلام می‌کند. (حالت
    «داخل پروکسی» در Aether 2.5.0 پشتیبانی نمی‌شود و وانمود نمی‌شود.)
  - **Tor (۱.۷.۱)**: Arti با پل‌های lyrebird، انتخاب کشور خروج (پیش‌فرض `ir`) و
    مهلت‌های واقعی اتصال مستقیم/پل؛ آمادگی فقط با گزارش `tor is ready`، پاسخ SOCKS5 و
    عبور داده تأیید می‌شود.
  - **Geph/URnetwork (۱.۷.۱)**: هر دو پیش از «متصل» شدن یک کاوش دادهٔ واقعی از SOCKS5
    انجام می‌دهند؛ URnetwork توضیح دستگاه (`SV VPN – <model>`) و روی شبکهٔ همراه کشور
    سلولی را هم به SDK می‌دهد.
  - **Geph 5.9.5**: کتابخانهٔ رسمی و بدون تغییر `libgeph.so` از APK رسمی Geph 5.9.5
    استخراج می‌شود و فقط روی `arm64-v8a` و `armeabi-v7a` در دسترس است (x86_64 پشتیبانی
    رسمی ندارد). در اولین اتصال، هسته روی همان گوشی یک پازل اثبات‌کار (PoW) حل می‌کند و
    یک حساب رایگان بی‌نام می‌سازد که کد آن به‌صورت خصوصی در حافظهٔ برنامه ذخیره می‌شود؛
    این مرحله ممکن است چند دقیقه طول بکشد. اتصال از طریق SOCKS5 محلی به sing-box داده
    می‌شود.
  - **URnetwork (۱.۶.۰)**: با SDK رسمی URnetwork (MPL-2.0) و پل Go سازگارشده از MLM VPN
    (`Original developer: mlmvpn`). بار اول پس از نمایش و **پذیرش صریح قوانین خدمات
    URnetwork** (<https://ur.network/terms>) یک حساب فوری بدون ایمیل/رمز ساخته می‌شود و
    عبارت بازیابی به کاربر نشان داده و در حافظهٔ خصوصی برنامه ذخیره می‌شود؛ کاربر
    می‌تواند عبارت را دوباره ببیند یا با «بازیابی حساب URnetwork» روی گوشی دیگر وارد شود.
    طرح رایگان URnetwork سهمیهٔ دادهٔ روزانه و محدودیت دستگاه دارد. فقط `arm64-v8a`.
  - **Lantern (۱.۶.۰)**: با هستهٔ متن‌باز Lantern یعنی Radiance (GPL-3.0) که با Go و NDK
    ساخته می‌شود؛ Radiance خودش در اولین اجرا یک حساب رایگان فوری می‌سازد، سرورها را
    انتخاب می‌کند و پروفایل/شناسهٔ دستگاه را در حافظهٔ خصوصی برنامه نگه می‌دارد. بدون
    ثبت‌نام و بدون کانفیگ. فقط `arm64-v8a`.
  - هسته‌های Aether و Geph به‌صورت فایل اجرایی در APK یکپارچه قرار دارند (WARP/Psiphon/Tor
    برای `arm64-v8a`، `armeabi-v7a` و `x86_64`؛ Geph فقط `arm64-v8a` و `armeabi-v7a`)؛
    URnetwork و Lantern در CI با Go از commitهای ثابت ساخته می‌شوند و فقط برای
    `arm64-v8a` در APK هستند. Aether/Geph هنگام بیلد از انتشارهای رسمی دریافت و با
    SHA-256 بررسی می‌شوند.
- **هستهٔ sing-box (نسخهٔ lx ‏1.14.6-lx.43)** داخل خود برنامه: پشتیبانی از VLESS
  (Reality / Vision / XHTTP / VLESS Encryption)، VMess، Trojan، Shadowsocks (کلیدهای
  `ss://` اوت‌لاین)، Hysteria2، Hysteria، TUIC، WireGuard و AmneziaWG، AnyTLS، SOCKS
  و HTTP.
- **افزودن کانفیگ و اشتراک**: از کلیپ‌بورد، لینک دستی (`vless://`، `vmess://`،
  `trojan://`، `ss://`، `hy2://`، `tuic://`، `wireguard://` و …)، کانفیگ کامل JSON
  سینگ‌باکس، کانفیگ Clash/Mihomo YAML، یا آدرس اشتراک (Subscription) با به‌روزرسانی
  خودکار و نمایش حجم/انقضا. کانفیگ‌های Argo، Mask و Mami که VLESS/VMess هستند هم از
  همین مسیر وارد می‌شوند.
- **منابع رایگان یکپارچه (به‌روزرسانی‌شده در ۱.۵.۰)**: دریافت کانفیگ‌های واقعی از منابع
  عمومی زیر، تست همهٔ کاندیدها با **HTTP واقعی از طریق خود پروکسی** و ذخیرهٔ حداکثر ۲۰
  کانفیگ سالم و سریع در گروه «رایگان» (تا ۹۶ کاندید در هر همگام‌سازی):
  - **Outline / Shadowmere**: API زندهٔ `shadowmere.xyz` (صفحه‌های ۱ تا ۴) و همچنین یک
    منبع آفلاین جداگانه شامل ۱۸۶ کلید `ss://` فعال که در `assets/free/shadowmere_seed.json`
    نگهداری می‌شود؛ برای شبکه‌هایی که API در آن‌ها فیلتر است.
  - **Amnezia (جدید در ۱.۶.۰)**: snapshot عمومی کانفیگ‌های WireGuard و AmneziaWG
    (`assets/free/amnezia_seed.json`) به‌عنوان منبع آفلاین؛ با sing-box-lx (پشتیبانی
    AmneziaWG) تجزیه و مانند بقیه با تست واقعی HTTP آزمایش می‌شود.
  - **Mahsa NG**: فایل‌های اشتراک عمومی `mahsanet/MahsaFreeConfig` برای دو اپراتور
    `mci` و `mtn` (چهار فایل برای هر کدام).
  - **OpenRay** (کلیدهای Shadowsocks/Outline)، **V2RayRoot** (VLESS)، **Multi-Proxy
    Config Fetcher**، **Kingo VPN**.
  - منابع قبلی: V2ray-Collector، Free-v2ray-Configs (Raydikalx)، TGConfeX،
    Automate-V2ray-Config-Collector، V2RayAggregator (Eternity)، Pawdroid/Free-servers،
    mfuu/v2ray، v2rayNG-Config و کانال‌های عمومی تلگرام.
  - بروزرسانی خودکار روزانه هنگام باز کردن یا برگشتن به برنامه (وقتی VPN متصل نیست) و
    دکمهٔ «بروزرسانی» دستی. در لیست سرورها می‌توان بین «همه / خودم / رایگان» فیلتر کرد و
    با یک دکمه به سریع‌ترین کانفیگ رایگان وصل شد.
- **کانال‌های تلگرام دلخواه و اشتراک‌گذاری از تلگرام**: در تب «سرورها» بخش «کانال‌های
  تلگرام من» می‌توان آیدی کانال‌های عمومی (`@name` یا `https://t.me/name`) را اضافه یا حذف
  کرد؛ هنگام بروزرسانی، پست‌های اخیر از `t.me/s/...` و آینهٔ RSS (`tg.i-c-a.su`) خوانده
  و کانفیگ‌هایشان استخراج و تست می‌شود. برای کانال‌های خصوصی یا وقتی تلگرام فیلتر است،
  در تلگرام روی پست «Share» بزن و «SV VPN» را انتخاب کن؛ برنامه کانفیگ‌ها و لینک‌های
  اشتراک متن را پیدا می‌کند و پس از تأیید تو اضافه می‌کند (بدون ورود به حساب تلگرام).
- **تست پینگ واقعی** از طریق خود پروکسی (HTTP 204) برای همهٔ سرورها یا سرور فعال.
- **OpenVPN واقعی** (هستهٔ ics-openvpn / OpenVPN 2.7): افزودن فایل `.ovpn` یا چسباندن
  متن کانفیگ، نام کاربری/رمز/رمز کلید خصوصی، اتصال، آمار مصرف و گزارش زنده.
- **تور (Tor)**: هم به‌صورت هستهٔ داخلی رایگان (Arti + پل‌های obfs4/snowflake) داخل
  SV VPN و هم از طریق اپ رسمی **Orbot** (تشخیص نصب، باز کردن اپ یا صفحهٔ نصب، با راهنمای
  اتصال).
- **سرویس‌های کانفیگ‌محور و Orbot**: Argo، Mask و Mami متن‌باز نیستند و هستهٔ قابل
  جاسازی ندارند، اما کانفیگ/اشتراک واقعی‌شان از بخش «سرورها» با sing-box داخل SV VPN
  اجرا می‌شود. Orbot رسمی همچنان به‌صورت گزینهٔ جایگزین تور (باز کردن/نصب) در دسترس است؛
  Lantern از ۱.۶.۰ به‌صورت هستهٔ داخلی Radiance اجرا می‌شود و دیگر میان‌بر اپ جداگانه
  ندارد.
- **تنظیمات**: اتصال خودکار در شروع برنامه، اتصال خودکار پس از روشن شدن گوشی، افزودن
  دکمهٔ Quick Settings، باز کردن تنظیمات VPN سیستم، مجوز اعلان.
- **گزارش زندهٔ** هسته‌ها: sing-box، OpenVPN و هسته‌های داخلی WARP/سایفون توربو/Tor/Geph/URnetwork/Lantern، همراه با دکمه‌های «کپی گزارش» و «اشتراک‌گذاری» برای فرستادن گزارش واقعی به پشتیبانی.
- **اعلان و نصب آپدیت درون‌برنامه‌ای**: هنگام باز شدن برنامه و برگشتن به آن، فایل
  `update.json` از GitHub Releases خوانده می‌شود (اول از آینهٔ `gh-proxy.com` برای
  شبکه‌های ایران، بعد آدرس‌های رسمی GitHub و jsDelivr). اگر نسخهٔ منتشرشده جدیدتر باشد،
  بنر **«برنامه آپدیت دارد»** با دکمهٔ «به‌روزرسانی» نمایش داده می‌شود. از نسخهٔ ۱.۵.۰
  فقط **یک APK یکپارچه (universal)** برای همهٔ معماری‌ها منتشر می‌شود؛ APK دانلود،
  SHA-256 بررسی و با `FileProvider` به نصب‌کنندهٔ اندروید تحویل داده می‌شود تا **روی
  نسخهٔ فعلی** نصب شود (بدون حذف برنامه و از دست رفتن کانفیگ‌ها). در تب «گزارش‌ها» بخش
  «به‌روزرسانی برنامه» امکان بررسی دستی، دیدن پیشرفت دانلود و لینک صفحهٔ انتشار را می‌دهد.
- **ارتباط با سازنده**: در تب «گزارش‌ها» بخش «ارتباط با سازنده» با ایمیل
  `farojen212@gmail.com` (باز کردن برنامهٔ ایمیل یا کپی) و تلگرام `@Sinasrcv` (باز کردن
  `https://t.me/Sinasrcv` یا کپی) قرار دارد.
- **بهبود روانی و پایداری**: لیست سرورها به‌صورت lazy ساخته می‌شود، استریم وضعیت اتصال
  فقط یک بار ساخته می‌شود، از به‌روزرسانی‌های تکراری و عملیات هم‌زمان جلوگیری می‌شود و
  تست کانفیگ‌های رایگان با شروع اتصال VPN فوراً لغو می‌شود.
- رابط کاربری تیره با فونت وزیرمتن، کاملاً فارسی و RTL.

## محدودیت‌های صادقانه

- این برنامه **هیچ سرور یا کانفیگ رایگانِ تضمینی و جعلی ندارد**. کانفیگ‌های رایگان از
  منابع عمومی و ناشناس (عمدتاً مخازن گیت‌هاب و جمع‌آورهای کانال‌های تلگرامی) گرفته
  می‌شوند؛ ممکن است کوتاه‌عمر، کند یا ناامن باشند و ترافیک شما را ثبت کنند. برای کارهای
  حساس از آن‌ها استفاده نکن. اتصال مطمئن با کانفیگ/اشتراک واقعی خودت، سرور OpenVPN
  خودت، هسته‌های داخلی رایگان WARP/Psiphon/Tor/Geph/URnetwork/Lantern یا Orbot برقرار
  می‌شود. هسته‌های داخلی هم به اینترنت آزاد و عبور از فیلترینگ نیاز دارند؛ سرعت و
  پایداری آن‌ها به شبکهٔ تو بستگی دارد. Tor معمولاً کند است و ممکن است چند دقیقه طول
  بکشد. Geph در اولین اجرا باید پازل اثبات‌کار حساب رایگان را حل کند و فقط روی
  `arm64-v8a` و `armeabi-v7a` موجود است؛ روی `x86_64` (مثلاً شبیه‌سازها) کارت Geph
  ناموجود نمایش داده می‌شود. **URnetwork و Lantern فقط روی `arm64-v8a`** هستند؛ روی
  `armeabi-v7a` و `x86_64` کارتشان با پیام صادقانهٔ ناموجودی نمایش داده می‌شود. UX
  URnetwork: ساخت حساب نیازمند پذیرش صریح قوانین URnetwork است، طرح رایگان سهمیهٔ روزانه
  دارد و عبارت بازیابی و توکن حساب در حافظهٔ خصوصی برنامه (بدون رمزنگاری سخت‌افزاری)
  ذخیره می‌شوند؛ اگر عبارت بازیابی را گم کنی راهی برای بازیابی حساب نیست. Lantern حساب
  رایگان فوری را خود هسته می‌سازد و ممکن است در شبکهٔ فعلی به سرورهایش دسترسی نباشد.
- کانال‌های تلگرامی (`t.me`) در ایران بدون VPN باز نمی‌شوند؛ به همین دلیل منابع اصلی از
  آینه‌های گیت‌هاب و jsDelivr خوانده می‌شوند و برای کانال‌ها علاوه بر `t.me/s/...` آینهٔ
  RSS هم امتحان می‌شود، ولی اگر هر دو در شبکهٔ تو فیلتر بودند دریافت مستقیم ناموفق
  می‌ماند؛ در این صورت از دکمهٔ «Share» تلگرام به SV VPN استفاده کن. کانال‌های خصوصی و
  گروه‌ها فقط با ورود به حساب تلگرام قابل خواندن خودکار بودند که به دلایل امنیتی پیاده
  نشده؛ برای آن‌ها هم Share کردن پست کار می‌کند. حداکثر آخرین پست‌های قابل‌نمایش هر
  کانال عمومی (حدود ۲۰ پست اخیر) خوانده می‌شود.
- بروزرسانی روزانه در پس‌زمینه (وقتی برنامه بسته است) انجام نمی‌شود؛ هنگام باز شدن
  برنامه، برگشتن به برنامه یا قطع شدن VPN اگر ۲۴ ساعت از آخرین بروزرسانی گذشته باشد
  اجرا می‌شود. برای تست کانفیگ‌ها باید VPN متصل نباشد.
- منابع عمومی ممکن است هر زمان تغییر کنند، حذف شوند یا از دسترس خارج شوند؛ در این صورت
  کانفیگ‌های سالم قبلی حفظ می‌شوند و می‌توانی منابع دلخواه را در
  `lib/services/free_configs_service.dart` اضافه یا ویرایش کنی. snapshot آفلاین
  Shadowmere نیز ممکن است با گذر زمان قدیمی شود و فقط جایگزین موقت است.
- **Mask VPN، Mami VPN و Argo VPN** متن‌باز نیستند و هسته یا API عمومی قابل جاسازی
  ندارند؛ SV VPN وانمود نمی‌کند که آن‌ها را جاسازی کرده است. اگر کانفیگ یا لینک اشتراک
  واقعی آن‌ها را داری، از تب «سرورها» وارد کن تا با sing-box داخل SV VPN اجرا شود.
  در مقابل سایفون توربو با هستهٔ رسمی متن‌باز `psiphon-tunnel-core`، Tor با Arti/lyrebird،
  WARP با Aether، Geph با `libgeph.so` رسمی، URnetwork با SDK رسمی آن و Lantern با هستهٔ
  متن‌باز Radiance داخل برنامه اجرا می‌شوند. هسته‌های داخلی روی `x86` ۳۲بیتی پشتیبانی
  نمی‌شوند؛ URnetwork و Lantern فقط `arm64-v8a` هستند و حجم APK را به‌طور محسوس (بیش از
  ۱۰۰ مگابایت اضافه) افزایش می‌دهند. کد سازگارشدهٔ URnetwork/Lantern/Geph، نردبان
  حامل‌های WARP و تصاویر `assets/images/mlm/` از MLM VPN (GPL-3.0) اعتبار
  «Original developer: mlmvpn» را در خود دارند. Aether 2.5.0 حالت «داخل پروکسی» برای
  سایفون ندارد؛ سایفون توربو صادقانه از حالت only استفاده می‌کند. اتصال‌ها فقط پس از
  کاوش دادهٔ واقعی SOCKS5 «متصل» اعلام می‌شوند و اگر شبکه یا فیلترینگ اجازه ندهد، خطای
  شفاف نمایش داده می‌شود.
- **رادار اینترنت** برای دیدن شبکهٔ واقعی گوشی ناچار است VPN خود برنامه را موقتاً خاموش
  کند؛ این کار فقط با تأیید کاربر انجام می‌شود و در پایان (حتی در صورت توقف یا خطا) VPN
  قبلی خودکار برمی‌گردد. بررسی روش‌های داخلی روی هستهٔ واقعی همان روش انجام می‌شود؛ پس
  اگر هسته‌ای روی معماری گوشی موجود نباشد یا حساب/سرور فعالی نباشد، نتیجهٔ آن صادقانه
  «نیاز به تنظیم/ناموجود/نامشخص» می‌ماند، نه «کار نمی‌کند». کندی یا قطعی شبکه ممکن است
  باعث شود بخشی از اندازه‌گیری‌ها انجام نشود و با «—» (اندازه‌گیری‌نشده) بماند. نتیجه‌ها
  به شبکهٔ همان لحظه (Wi‑Fi/اپراتور) گره می‌خورند و با تغییر شبکه، بررسی تازه لازم است.
- در اندروید هر لحظه فقط یک VPN می‌تواند فعال باشد؛ با اتصال OpenVPN، اتصال sing-box یا
  یکی از هسته‌های داخلی (و برعکس) یا Orbot قطع می‌شود.
- بستهٔ نصبی با کلید debug ثابت SV VPN امضا شده است (برای استفادهٔ شخصی و آپدیت درجا
  مناسب است؛ برای انتشار عمومی باید با keystore خصوصی امضا شود).
- برای نصب آپدیت درون‌برنامه‌ای باید یک بار اجازهٔ «نصب برنامه‌های ناشناس» (Install unknown
  apps) را به SV VPN بدهی؛ پس از باز کردن آن تنظیمات و برگشت به برنامه، نصب به‌صورت
  خودکار ادامه پیدا می‌کند. نصب آپدیت ممکن است VPN فعال را قطع کند.
- APK آپدیت باید با **همان کلیدی** امضا شده باشد که نسخهٔ نصب‌شده با آن امضا شده است،
  وگرنه اندروید نصب را رد می‌کند (برنامه قبل از باز کردن نصب‌کننده این را بررسی و پیام
  فارسی نشان می‌دهد). نسخه‌های محلی همین محیط و ورک‌فلو CI هر دو با یک کلید debug ثابت
  امضا می‌شوند (اثر انگشت `AE:FF:91:37:…:B9:54`) و ورک‌فلو اثر انگشت هر APK را قبل از
  انتشار بررسی می‌کند. برای انتشار عمومی از ابتدا یک keystore ثابت و خصوصی بساز.
- بررسی آپدیت به اینترنت نیاز دارد؛ اگر GitHub و آینه‌های `gh-proxy.com` و jsDelivr در
  دسترس نباشند، بررسی خودکار بی‌صدا ناموفق می‌ماند و در بررسی دستی پیام خطا نشان داده
  می‌شود. پیام آپدیت فقط وقتی می‌آید که در `update.json`ِ منتشرشده `versionCode` از
  نسخهٔ نصب‌شده بزرگ‌تر باشد.
- مخزن میزبان آپدیت (`farojen212-collab/sv-vpn` در `lib/app_info.dart`) باید Public بماند
  تا برنامه بدون توکن بتواند `update.json` و APK را دریافت کند.
- **مجوزها**: هسته‌های `sing_box`، `openvpn_flutter`، `Aether` (AGPL-3.0، شامل Tor/Arti
  با مجوز BSD-3 و lyrebird با GPL-3.0)، `psiphon-tunnel-core` (GPL-3.0) و Radiance/Lantern
  (GPL-3.0) متن‌باز هستند؛ SDK رسمی URnetwork تحت MPL-2.0 است و پل‌های آن GPL-3.0؛
  کتابخانهٔ Geph 5 طبق README پروژه «عموماً MPL-2.0» و کتابخانه‌های سطح پایین آن
  «عموماً ISC» هستند (در `Cargo.toml` workspace مقدار `ISC` آمده و در درخت
  `geph-android` فایل ROOT LICENSE یافت نشد). در نتیجه توزیع این برنامه تحت **GPL-3.0**
  است و متن کامل مجوزها، اعلان Geph/URnetwork/Lantern، اعتبار MLM VPN و منابع داده در
  پوشهٔ [`licenses/`](licenses/) قرار دارد.

## ساخت و نصب

پیش‌نیازها: Flutter 3.44+، JDK 17، Android SDK (platform 36، build-tools 36، NDK 28.2)
و Go 1.27+ (برای ساخت هسته‌های URnetwork و Lantern؛ NDK clang برای Lantern لازم است).

```powershell
flutter pub get
flutter build apk --release --no-pub
```

خروجی یک **APK یکپارچه (universal)** است:

- `build/app/outputs/flutter-apk/app-release.apk` ← شامل `arm64-v8a`، `armeabi-v7a` و
  `x86_64`؛ برای انتشار با نام `SV-VPN-<version>-universal.apk` کپی می‌شود.

آیکون‌های برنامه از فایل‌های `design/app_icon_master.svg` و `design/app_icon_legacy.svg`
ساخته می‌شوند؛ برای بازسازی PNGهای `mipmap-*` بعد از تغییر طراحی دستور
`python tool/make_icons.py` را اجرا کن (نیازمند Pillow).

> نکته: اگر شبکه‌ات به `dl.google.com` یا `repo.maven.apache.org` دسترسی یا سرعت
> ندارد (مثل بعضی ISPهای ایران)، در `android/build.gradle.kts` و
> `~/.gradle/init.d/aliyun-mirrors.gradle` آینه‌های Tencent/Huawei/Aliyun قبل از
> مخازن رسمی اضافه شده‌اند (مخازن رسمی به‌عنوان fallback باقی مانده‌اند) و موتور
> OpenVPN با فیلتر `includeGroup("com.github.nizwar")` مستقیم از JitPack گرفته
> می‌شود تا آینه‌هایی که فقط POM را دارند AAR را از کار نیندازند. در init script
> نباید `allprojects { repositories { ... } }` اضافه کرد چون بیلد داخلی
> `flutter_tools/gradle` از `FAIL_ON_PROJECT_REPOS` استفاده می‌کند؛ به‌جایش از
> `settings.dependencyResolutionManagement.repositories` استفاده شده است. اگر
> خارج از ایران هستی می‌توانی این آینه‌ها را حذف کنی.

هسته‌های داخلی در گیت ذخیره نمی‌شوند و هنگام بیلد دانلود و بررسی می‌شوند:

- `prepareAetherCore`: سه آرشیو رسمی `aether-android-{arm64,armv7,x86_64}.tar.gz` را از
  GitHub Releases (با آینه‌های `gh-proxy.com` و `ghproxy.net`) دانلود، SHA-256 را بررسی و
  `libaether.so` / `libpsiphon.so` / `liblyrebird.so` را در
  `android/build/generated/aetherJniLibs/<abi>/` استخراج می‌کند. آرشیوها در
  `android/build/aether-cache/` کش می‌شوند.
- `prepareGephCore`: فایل APK رسمی Geph 5.9.5 را از آینه‌های رسمی Backblaze B2 و Exoscale
  دانلود، SHA-256 آن را با
  `52d6b1441e398a70ce7b8825aea1db28616f673e02d68a7f61a5d4de80bf006a` بررسی و
  `libgeph.so` را برای `arm64-v8a` و `armeabi-v7a` در
  `android/build/generated/gephJniLibs/<abi>/` استخراج می‌کند. APK در
  `android/build/geph-cache/` کش می‌شود.
- `prepareUrnetworkCore`: کد Go در `android/app/src/main/go/urnetwork-core/` را با SDK
  رسمی URnetwork در commitهای ثابت (فهرست در `android/app/build.gradle.kts`) و
  `CGO_ENABLED=0` برای `arm64-v8a` می‌سازد و `liburnetwork.so` را در
  `android/build/generated/urnetworkJniLibs/arm64-v8a/` می‌گذارد. tarballها و کد
  استخراج‌شده در `android/build/urnetwork-cache/` کش می‌شوند.
- `prepareLanternCore`: پوشش `tool/lanternproxy/main.go` را روی Radiance در commit ثابت
  `a70b98570fe123131679c5e298c8be68f0ce3073` با تگ‌های `novpn,...`، `CGO_ENABLED=1` و
  NDK clang (لینک استاتیک libstdc++) برای `arm64-v8a` می‌سازد و `liblantern.so` را در
  `android/build/generated/lanternJniLibs/arm64-v8a/` می‌گذارد. آرشیو و کد در
  `android/build/lantern-cache/` کش می‌شوند. ورک‌فلو CI علاوه بر کش هسته‌ها، کش ماژول‌ها
  و بیلد Go و NDK 28.2 را هم فراهم و وجود `liburnetwork.so`/`liblantern.so` و نبود وابستگی
  `libc++_shared.so` را در APK بررسی می‌کند.

APKها با `useLegacyPackaging = true` ساخته می‌شوند تا فایل‌های اجرایی هنگام نصب در
`nativeLibraryDir` به‌صورت قابل اجرا استخراج شوند. متن مجوزها و اعلان‌ها در `licenses/`
نگهداری می‌شود.

فایل APK را روی گوشی کپی کن، نصب از منابع نامشخص را اجازه بده و نصبش کن. در اولین
اتصال، اندروید اجازهٔ VPN را می‌خواهد که باید تأیید شود.

## انتشار نسخهٔ جدید و آپدیت درون‌برنامه‌ای

مخزن عمومی آپدیت: <https://github.com/farojen212-collab/sv-vpn> (ثابت‌شده در
`lib/app_info.dart`). از نسخهٔ ۱.۵.۰ هر GitHub Release شامل **یک APK یکپارچه** با نام
`SV-VPN-<version>-universal.apk` و فایل `update.json` است. برنامه `update.json` را از
`releases/latest/download/update.json` (با آینهٔ `gh-proxy.com`) یا
`raw.githubusercontent.com/.../main/update.json` می‌خواند.

### طرح شمارهٔ نسخه

- نسخه‌های ۱.۳.۰ تا ۱.۴.۱ به‌صورت split-per-abi منتشر شدند: Flutter به versionCode
  خام برای `armeabi-v7a` عدد ۱۰۰۰، برای `arm64-v8a` عدد ۲۰۰۰ و برای `x86_64` عدد ۴۰۰۰
  اضافه می‌کرد (مثلاً ۱.۴.۱+1002 به‌صورت خام ۲۰۰۲/۳۰۰۲/۵۰۰۲ بود) و برنامه‌های قدیمی
  این آفست را کم می‌کردند.
- از ۱.۵.۰ یک APK یکپارچه بدون آفست ABI منتشر می‌شود؛ برای اینکه اندروید آن را روی
  همهٔ دستگاه‌هایی که نسخهٔ split (تا خام ۵۰۰۲) دارند به‌عنوان آپدیت بپذیرد،
  versionCode خام باید بزرگ‌تر از ۵۰۰۲ باشد. بنابراین محدودهٔ ۶۰۰۰ به بالا رزرو شده و
  نسخهٔ `1.5.0+6003` منتشر می‌شود. `MainActivity.baseVersionCode(raw)` برای کدهای
  `>= 6000` خودِ عدد خام را برمی‌گرداند و برای نسخه‌های قدیمی‌تر منطق قدیمی را نگه
  می‌دارد تا کلاینت‌های ۱.۴.۱ هم آپدیت ۶۰۰۳ را بپذیرند. نسخه‌های بعدی باید versionCode
  بزرگ‌تر از ۶۰۰۳ داشته باشند (مثلاً ۶۰۰۴، ۶۰۰۵، …).

مراحل انتشار نسخهٔ جدید (مثلاً `1.5.0+6003`):

۱. نسخه را در `pubspec.yaml` (مثلاً `version: 1.5.0+6003`) و هم‌زمان
   `kAppVersionName` / `kAppVersionCode` را در `lib/app_info.dart` به‌روز کن و متن
   تغییرات را در `CHANGELOG.md` بنویس. `versionCode` در `update.json` همان عدد بعد از
   `+` است (برای نسخه‌های یکپارچه عدد مطلق `>= 6000`).
۲. تغییرات را روی `main` push کن و تگ نسخه را بزن:
   ```powershell
   git add -A
   git commit -m "SV VPN 1.5.0"
   git push origin main
   git tag v1.5.0
   git push origin v1.5.0
   ```
۳. از این به بعد همه‌چیز خودکار است: ورک‌فلو `.github/workflows/release.yml` روی
   گیت‌هاب با همان کلید امضا (secret `TAKVPN_DEBUG_KEYSTORE_B64`) APK یکپارچه را می‌سازد،
   analyze و test را اجرا می‌کند، versionCode خام و وجود هر سه معماری `arm64-v8a`،
   `armeabi-v7a` و `x86_64` و اثر انگشت گواهی را بررسی می‌کند، فایل را با نام
   `SV-VPN-<version>-universal.apk` آماده می‌کند، `update.json` را با `apkUrl` و
   `apkSha256` می‌سازد، GitHub Release را با یک APK و `update.json` منتشر می‌کند و
   `update.json` شاخهٔ `main` را هم به‌روز می‌کند. (با `workflow_dispatch` هم می‌توان
   دستی اجرا کرد.) ورک‌فلو مسیر keystore را در `android/key.properties` (که در
   `.gitignore` است) ثابت می‌کند تا Gradle هرگز کلید debug تازه نسازد.
۴. اگر می‌خواهی نسخه را دستی و از روی APK یکپارچه منتشر کنی:
   ```powershell
   cp build/app/outputs/flutter-apk/app-release.apk release/SV-VPN-1.5.0-universal.apk
   .\tool\make_update_json.ps1 -VersionName 1.5.0 -VersionCode 6003 -Changelog "تغییرات این نسخه"
   gh release create v1.5.0 release/SV-VPN-1.5.0-universal.apk --repo farojen212-collab/sv-vpn --title "SV VPN 1.5.0" --notes-file CHANGELOG.md
   gh release upload v1.5.0 update.json --repo farojen212-collab/sv-vpn --clobber
   ```
   و `update.json` و تغییرات کد را در `main` هم commit و push کن.

> ⚠️ کلید امضا: نسخه‌های محلی و ورک‌فلو هر دو با یک کلید debug ثابت (اثر انگشت
> گواهی `AE:FF:91:37:…:B9:54`) امضا می‌شوند تا آپدیت روی نسخهٔ نصب‌شده رد نشود.
> این کلید به‌صورت secret در مخزن گیت‌هاب ذخیره شده است
> (`TAKVPN_DEBUG_KEYSTORE_B64`). اگر روزی keystore را عوض کردی، کاربران باید یک
> بار برنامه را حذف و نسخهٔ جدید را نصب کنند. برای انتشار عمومی، یک keystore
> خصوصی واقعی بساز و همان را در CI هم استفاده کن.

ساختار `update.json` نسخهٔ ۱.۵.۰ (یک APK یکپارچه):

```json
{
  "versionCode": 6003,
  "versionName": "1.5.0",
  "publishedAt": "2026-01-01T00:00:00Z",
  "changelog": "تغییرات این نسخه",
  "apkUrl": "https://github.com/farojen212-collab/sv-vpn/releases/download/v1.5.0/SV-VPN-1.5.0-universal.apk",
  "apkSha256": "…"
}
```

نکته‌ها:

- `UpdateService` هم ساختار جدید `apkUrl`/`apkSha256` و هم ساختار قدیمی
  `apkUrls`/`sha256` را می‌خواند.
- آدرس `apkUrl` باید کامل (`https://…`) باشد؛ اگر لینک `github.com` باشد، برنامه خودش
  اول `https://gh-proxy.com/<لینک>` و بعد لینک اصلی را امتحان می‌کند. برای
  `raw.githubusercontent.com` هم آینهٔ jsDelivr در فهرست بررسی `update.json` هست.
- SHA-256 هر APK در دانلود و دوباره در سمت Kotlin قبل از نصب بررسی می‌شود؛ اگر
  ناهم‌خوان باشد دانلود دور ریخته می‌شود.
- اگر APK با کلید دیگری امضا شده باشد، برنامه خطای `signature_mismatch` را قبل از نصب
  تشخیص می‌دهد. APKهای نسخه‌های بعدی را با همان keystore/محیطی بساز که نسخهٔ نصب‌شده روی
  گوشی را ساخته‌ای.
- «ارتباط با سازنده»: ایمیل `farojen212@gmail.com` و تلگرام
  [@Sinasrcv](https://t.me/Sinasrcv) — قابل ویرایش در `lib/app_info.dart`.

## ساختار کد

- `lib/main.dart` — راه‌اندازی هستهٔ sing-box، OpenVPN، کانفیگ‌های رایگان و بررسی آپدیت
- `lib/app_info.dart` — نام/نسخهٔ برنامه، ایمیل و تلگرام سازنده، آدرس مخزن، اعتبار
  MLM VPN و فهرست آدرس‌های `update.json`
- `lib/app_state.dart` — وضعیت مشترک (تب فعال، شمارندهٔ تغییر سرورها)
- `lib/theme.dart` — پالت تیرهٔ سرمه‌ای/آبی، رنگ‌ها و تم برنامه
- `lib/services/openvpn_controller.dart` — پوشش موتور OpenVPN و ذخیرهٔ پروفایل‌ها
- `lib/services/free_configs_service.dart` — دریافت از منابع عمومی/تلگرامی (از جمله
  Outline/Shadowmere با snapshot آفلاین، Mahsa NG، OpenRay و …)، استخراج و حذف
  تکراری‌ها، تست واقعی با `pingServers`، ذخیرهٔ سالم‌ها و بروزرسانی روزانه
- `lib/services/update_service.dart` — خواندن `update.json` (تک‌فایل یا نقشهٔ قدیمی)،
  مقایسهٔ نسخه، دانلود APK با پیشرفت/لغو/آینه، بررسی SHA-256 و هماهنگی نصب
- `lib/services/native_bridge.dart` + `MainActivity.kt` — پل Kotlin برای باز کردن
  اپ‌های رسمی و لینک‌ها، خواندن نسخه/ABI دستگاه، بررسی امضا و نسخهٔ APK و باز کردن
  نصب‌کنندهٔ اندروید با `FileProvider`؛ `baseVersionCode` سازگار با نسخه‌های قدیمی
- `lib/services/embedded_cores_service.dart` + `android/app/src/main/kotlin/com/takwan/takvpn/EmbeddedCores.kt`
  — راه‌اندازی هسته‌های داخلی WARP/Psiphon/Tor/Geph/URnetwork/Lantern، بررسی آماده‌بودن
  SOCKS5 محلی، اتصال sing-box به آن با مستثنا کردن بستهٔ خود برنامه از تونل، و پاک‌سازی
  پردازه‌های فرزند
- `android/app/src/main/kotlin/com/takwan/takvpn/AetherSupport.kt` — نردبان حامل‌های WARP
  (H3/H2/H2+Fragment/H2+Semi-Python)، محیط TLS، به‌خاطر‌سپاری حامل هر شبکه در
  `aether_carrier`، رتبهٔ سایفون در `sv_psiphon`، پارسر گزارش و تشخیص panic
- `android/app/src/main/kotlin/com/takwan/takvpn/SocksProbe.kt` — کاوش واقعی داده از
  SOCKS5 (greeting + HTTP 204 از `connectivitycheck.gstatic.com`/`cp.cloudflare.com` +
  fallback TCP) برای تأیید اتصال همهٔ هسته‌ها
- `android/app/src/main/kotlin/com/takwan/takvpn/GephCore.kt` — پل Geph 5: ساخت/خواندن
  حساب بی‌نام با PoW، پیکربندی، کنترل RPC روی unix socket و پردازهٔ SOCKS5 محلی (با
  اقتباس از MLM VPN و اعتبار در سرآیند فایل)
- `android/app/src/main/kotlin/com/takwan/takvpn/UrnetworkCore.kt` +
  `android/app/src/main/go/urnetwork-core/` — پل URnetwork: ساخت/بازیابی حساب فوری با
  پذیرش قوانین، ذخیرهٔ خصوصی عبارت بازیابی، خواندن DNS سیستم و پردازهٔ SOCKS5 (پل Go
  سازگارشده از MLM VPN با اعتبار mlmvpn)
- `android/app/src/main/kotlin/com/takwan/takvpn/LanternCore.kt` +
  `tool/lanternproxy/main.go` — پل و پوشش Lantern روی Radiance (GPL-3.0): اجرای پردازهٔ
  SOCKS5/HTTP با کنترل stdin و پروفایل خصوصی
- `assets/images/mlm/` — تصاویر برنامه (Scout/رادار، سایفون، Flux، Mae، Doctor، MLM AI و
  …) برگرفته از MLM VPN (GPL-3.0؛ Original developer: mlmvpn) برای کاشی‌های صفحهٔ اصلی
- `assets/free/shadowmere_seed.json` — snapshot ۱۸۶ کلید `ss://` فعال Shadowmere به‌عنوان
  منبع آفلاین Outline
- `assets/free/amnezia_seed.json` — snapshot عمومی کانفیگ‌های WireGuard/AmneziaWG آمَنِزیا
  به‌عنوان منبع آفلاین
- `lib/screens/home_tab.dart` — صفحهٔ اصلی با کارت اتصال، دکمهٔ دایره‌ای، شبکهٔ آیکون‌ها،
  جست‌وجوی سریع، آمار، پینگ، بنر آپدیت و پشتیبانی
- `lib/screens/root_shell.dart` — ناوبری شناور پایین، پس‌زمینهٔ زندهٔ محیط و مدیریت
  اشتراک‌گذاری از تلگرام
- `lib/widgets/ambient_background.dart` — پس‌زمینهٔ زندهٔ نورهای شناور با الهام از
  محیط MLM VPN (اعتبار mlmvpn در سرآیند فایل)
- `lib/services/radar/` — «رادار اینترنت» سازگارشده از MLM Scout: مدل/قواعد
  (`radar_models.dart`)، سوکت واسط (`socks_relay.dart`)، کاوش‌های شبکه (`radar_net.dart`)،
  امتیازدهی/خلاصه (`radar_score.dart`)، تشخیص خط (`radar_line.dart`) و کنترلر/ذخیرهٔ
  ۵ بررسی اخیر (`radar_controller.dart`؛ Original developer: mlmvpn)
- `lib/screens/radar_screen.dart` — صفحهٔ «رادار اینترنت» با انیمیشن رادار، نتیجهٔ بهترین
  انتخاب، جزئیات هر روش، ادامهٔ بررسی نیمه‌کاره و تاریخچه
- `lib/screens/flux_screen.dart`، `quick_connect_screen.dart`، `doctor_screen.dart`،
  `game_booster_screen.dart`، `routing_settings_screen.dart`، `engine_settings_screen.dart`،
  `engine_catalog_screen.dart` — صفحه‌های جدید ۱.۸.۰ (FLUX، اتصال سریع، دکتر کلودفلر/اسکن
  IP، بوستر بازی، مسیریابی هوشمند، تنظیمات موتورها و کاتالوگ صادقانهٔ موتورها)
- `lib/services/engine_options_service.dart`، `network_doctor_service.dart`،
  `game_service.dart` — مدل/ذخیرهٔ گزینه‌های Aether/Tor، اندازه‌گیری واقعی DNS/TCP/TLS و
  اسکن IPv4، و DNS wire/رقابت DNS/پینگ بازی (با اعتبار mlmvpn برای داده‌های بازی و DNS)
- `lib/screens/servers_tab.dart` — مدیریت کانفیگ‌ها، اشتراک‌ها و کانفیگ‌های رایگان
- `lib/screens/openvpn_tab.dart` — مدیریت پروفایل‌های OpenVPN
- `lib/screens/services_tab.dart` — هسته‌های داخلی رایگان
  (WARP/سایفون توربو/Tor/Geph/URnetwork/Lantern)، منابع رایگان یکپارچه، Orbot و راهنمای
  Argo/Mask/Mami
- `lib/screens/logs_tab.dart` — گزارش‌ها (با کپی/اشتراک‌گذاری گزارش)، تنظیمات،
  به‌روزرسانی برنامه، ارتباط با سازنده و دربارهٔ برنامه/مجوزها
- `tool/make_update_json.ps1` — ساخت `update.json` از APK یکپارچه برای انتشار دستی
- `tool/make_icons.py` + `design/` — طراحی مادر آیکون (SVG/PNG) و ساخت `mipmap-*`های
  اندروید (آیکون قدیمی گردگوشه و لایهٔ foreground آیکون adaptive)
- `licenses/` — متن مجوزها، اعلان Geph (MPL-2.0/ISC)، URnetwork (MPL-2.0)،
  Radiance/Lantern (GPL-3.0)، اعتبار MLM VPN و فهرست منابع
