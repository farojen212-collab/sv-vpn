# مجوزها و اعلان‌های شخص ثالث

SV VPN (شناسهٔ بستهٔ `com.takwan.takvpn`) به دلیل استفاده از هسته‌های متن‌باز زیر، تحت
**GPL-3.0** توزیع می‌شود. متن کامل مجوزها و اعلان‌های شخص ثالث همان‌طور که در آرشیو رسمی
Aether v2.5.0 آمده است در همین پوشه نگهداری می‌شود:

| مؤلفه | نسخه | مجوز | کد منبع |
|---|---|---|---|
| Aether (شامل WARP/MASQUE و Arti Tor) | v2.5.0 | AGPL-3.0 | <https://github.com/CluvexStudio/Aether/tree/v2.5.0> |
| Tor / Arti (داخل Aether) | همراه Aether v2.5.0 | BSD-3-Clause | <https://gitlab.torproject.org/tpo/core/arti> |
| lyrebird (پل‌های obfs4/snowflake) | همراه Aether v2.5.0 | GPL-3.0 | <https://gitlab.torproject.org/tpo/anti-censorship/pluggable-transports/lyrebird> |
| psiphon-tunnel-core | v2.0.44 | GPL-3.0 | <https://github.com/Psiphon-Labs/psiphon-tunnel-core> |
| sing-box (هستهٔ lx) | 1.14.6-lx.43 | GPL-3.0 | <https://github.com/SagerNet/sing-box> |
| OpenVPN for Android (ics-openvpn) / openvpn_flutter | طبق افزونهٔ Flutter | GPL | <https://github.com/schwabe/ics-openvpn> |
| Geph 5 (`libgeph.so` رسمی و بدون تغییر) | 5.9.5 | عموماً MPL-2.0؛ کتابخانه‌های سطح پایین عموماً ISC | <https://github.com/geph-official/geph5> |
| URnetwork SDK (داخل `liburnetwork.so`؛ پل Go: `android/app/src/main/go/urnetwork-core`) | SDK commit `a9197cdc58535131442ee683b1dc32096f0245aa` و ماژول‌های هم‌خانوادهٔ `urnetwork/connect`، `urnetwork/glog`، `urnetwork/goidenticons`، `urnetwork/gvisor` | SDK: MPL-2.0؛ پل Go اقتباس‌شده: GPL-3.0 | <https://github.com/urnetwork/sdk> |
| Lantern / Radiance (داخل `liblantern.so`؛ پوشش: `tool/lanternproxy`) | commit `a70b98570fe123131679c5e298c8be68f0ce3073` | GPL-3.0 | <https://github.com/getlantern/radiance> |

## اعلان Geph

- فایل‌های اجرایی `libgeph.so` (arm64-v8a و armeabi-v7a) بدون هیچ تغییری از APK رسمی
  Geph 5.9.5 استخراج می‌شوند (SHA-256 کل APK رسمی:
  `52d6b1441e398a70ce7b8825aea1db28616f673e02d68a7f61a5d4de80bf006a`). آینه‌های رسمی:
  `https://f001.backblazeb2.com/file/geph4-dl/geph-releases/android-stable/5.9.5/geph-android.apk`
  و
  `https://sos-ch-dk-2.exo.io/utopia/geph-releases-new/android-stable/5.9.5/geph-android.apk`.
- طبق README پروژهٔ `geph5`، کد آن «عموماً تحت MPL 2.0» و کتابخانه‌های سطح پایین مانند
  `sillad` «عموماً تحت ISC» هستند؛ فیلد `license` در `Cargo.toml` workspace مقدار `ISC`
  دارد و در درخت `geph-official/geph-android` فایل ROOT LICENSE یافت نشد. به همین دلیل
  هر دو متن مجوز MPL-2.0 و ISC در همین پوشه قرار داده شده و ادعای مجوز واحد نمی‌شود.
- پل Kotlin مربوط به Geph در `GephCore.kt` و بخش‌هایی از `EmbeddedCores.kt` با اقتباس از
  طراحی و کد GPL-3.0 پروژهٔ MLM VPN نوشته شده‌اند. SV VPN تحت GPL-3.0 توزیع می‌شود
  که با مجوز GPL-3.0 پروژهٔ MLM VPN سازگار است.

## اعلان URnetwork

- `liburnetwork.so` از کد پل Go در `android/app/src/main/go/urnetwork-core/` (سازگارشده با
  SV VPN از `urnetwork-core` پروژهٔ MLM VPN، GPL-3.0، با اعتبار «Original developer:
  mlmvpn») به‌همراه SDK رسمی URnetwork و ماژول‌های وابستهٔ آن در commitهای ثابت جدول بالا
  ساخته می‌شود. SDK و ماژول‌های آن در زمان بیلد با تسک Gradle `prepareUrnetworkCore` دریافت
  و وابستگی‌هایشان در `go.sum` قفل شده است؛ متن مجوز MPL-2.0 در `MPL-2.0.txt` قرار دارد.
- URnetwork سرویس BringYour, Inc. است. SV VPN حساب URnetwork را فقط پس از پذیرش صریح
  «قوانین خدمات URnetwork» (<https://ur.network/terms>) در برنامه می‌سازد. حساب فوری بدون
  ایمیل/رمز عبور است و طرح رایگان آن سهمیهٔ دادهٔ روزانه دارد. عبارت بازیابی و توکن حساب
  در حافظهٔ خصوصی برنامه (`takvpn_urnetwork` و `files/urnetwork/account/jwt`) نگهداری
  می‌شوند و با سخت‌افزار رمزنگاری نمی‌شوند.
- کد پل Go و پوشش Kotlin (`UrnetworkCore.kt`) بخشی از کد منبع GPL-3.0 همین مخزن‌اند؛
  فایل اجرایی `liburnetwork.so` در گیت ذخیره نمی‌شود و در CI ساخته می‌شود.

## اعلان Lantern / Radiance

- `liblantern.so` از پوشش کوچک `tool/lanternproxy/main.go` (GPL-3.0) روی بک‌اند رسمی کلاینت
  Lantern، یعنی `github.com/getlantern/radiance` در commit ثابت
  `a70b98570fe123131679c5e298c8be68f0ce3073`، با تگ‌های `novpn` ساخته می‌شود. Radiance تحت
  GPL-3.0 است و متن مجوز آن در `lyrebird-LICENSE-GPL3.txt` (متن کامل GPL-3.0) قرار دارد.
- Radiance در اولین اجرا خودش یک حساب رایگان فوری می‌سازد و سرورها/شناسهٔ دستگاه را در
  `files/lantern/profile` نگه می‌دارد؛ SV VPN هیچ حساب شخصی‌ای را داخل برنامه جاسازی نمی‌کند.
  `liblantern.so` با NDK clang به‌صورت استاتیک به کتابخانهٔ استاندارد C++ لینک می‌شود و در
  گیت ذخیره نمی‌شود.
- پوشش Go و پل Kotlin (`LanternCore.kt`) بخشی از کد منبع GPL-3.0 همین مخزن‌اند.

## اعلان و اعتبار MLM VPN (بند ۷ مجوز GPLv3)

رابط کاربری SV VPN (صفحهٔ اصلی، پالت Material 3 Google Dark، پس‌زمینهٔ زندهٔ نورها،
کارت‌های شیشه‌ای/تیره، کاشی‌های برنامه، ناوبری شناور، کارت‌های هسته و چیدمان خدمات) با
الهام و اقتباس از پروژهٔ **MLM VPN** بازطراحی شده و «رادار اینترنت» SV VPN پرت‌شده و
سازگارشدهٔ MLM Scout در همان پروژه است: قواعد و مدل نتیجه
(`lib/services/radar/radar_models.dart`)، موتور و چرخهٔ بررسی
(`radar_controller.dart`)، امتیازدهی و خلاصه (`radar_score.dart`)، کاوش‌های شبکه
(`radar_net.dart`)، تشخیص خط (`radar_line.dart`)، سوکت واسط (`socks_relay.dart`) و صفحهٔ
رادار (`lib/screens/radar_screen.dart`). پل‌های Geph، URnetwork و Lantern (از جمله پوشش
Go هستهٔ URnetwork)، نردبان حامل‌های WARP در `EmbeddedCores.kt`/`AetherSupport.kt` و
تصاویر برنامه در `assets/images/mlm/` (ic_app_scout.png، ic_app_psiphon.png،
ic_app_flux.png، ic_app_mae.png، ic_app_doctor.webp، ic_app_mlm_ai.webp) نیز از کد و
دارایی‌های همان پروژهٔ GPL-3.0 اقتباس شده‌اند. فایل‌های اقتباسی سرآیند اعتبار دارند و
متن کامل GPL-3.0 در `lyrebird-LICENSE-GPL3.txt` است. طبق شرط اعتبارسنجی (attribution)
پروژهٔ MLM VPN در بند ۷ مجوز GPLv3:

> **Original developer: mlmvpn** — <https://github.com/mlmvpn> —
> <https://github.com/mlmvpn/mlmvpn_android>

این اعتبار در README، بخش «درباره SV VPN» داخل برنامه و سرآیند فایل‌های اقتباسی نیز
آمده است.

در نسخهٔ ۱.۸.۰ نیز پایگاه‌دادهٔ بازی‌ها و DNSهای گیمینگ/بایپس/بین‌المللی
(`lib/services/game_service.dart`، پورت‌شده از `GameDatabase.kt` و `GameDnsList.kt` پروژهٔ MLM VPN)،
گزینه‌های راه‌اندازی Aether (`lib/services/engine_options_service.dart` و صفحهٔ «تنظیمات موتورها»،
با الهام از `AetherOptions.kt` و نگاشت به متغیرهای محیطی واقعی Aether 2.5.0)، و ایده/رابط صفحه‌های
FLUX، اتصال سریع، دکتر کلودفلر و کاتالوگ موتورها با الهام از همان پروژه ساخته شده‌اند. کد یا دارایی‌ای
که در مخزن عمومی MLM VPN موجود نبود (مانند هستهٔ Gereh، FENIX، کلیدها/رله‌های خصوصی و
سرویس‌های وابسته به حساب کاربر) کپی یا جعل نشده و نبود آن‌ها در کاتالوگ برنامه صادقانه اعلام شده است.

## منابع کانفیگ رایگان

SV VPN هیچ کانفیگ یا سرور رایگانی را جعل نمی‌کند. کانفیگ‌ها هنگام «بروزرسانی» از منابع
عمومی زیر دریافت، با تست واقعی HTTP آزمایش و فقط موارد سالم ذخیره می‌شوند. کد این منابع
در برنامه قرار ندارد و فقط نشانی عمومی آن‌ها خوانده می‌شود:

- **Outline / Shadowmere** — API زندهٔ <https://shadowmere.xyz/api/proxies/> و یک
  snapshot از ۱۸۶ کلید `ss://` فعال که در `assets/free/shadowmere_seed.json` به‌عنوان
  منبع آفلاین/جایگزین برای شبکه‌هایی که API در آن‌ها فیلتر است نگهداری می‌شود. کلیدهای
  Shadowsocks دادهٔ عمومی هستند و ممکن است ناپایدار یا ناشناس باشند.
- **Amnezia (WireGuard/AmneziaWG)** — snapshot عمومی کانفیگ‌های WireGuard و AmneziaWG
  (خروجی seed اپ عمومی Amnezia) که در `assets/free/amnezia_seed.json` به‌عنوان منبع
  آفلاین نگهداری می‌شود و با sing-box-lx (با پشتیبانی AmneziaWG) تجزیه و با تست واقعی
  HTTP آزمایش می‌شود. این کانفیگ‌ها دادهٔ عمومی و ممکن است ناپایدار یا ناشناس باشند.
- **Mahsa NG** — فایل‌های اشتراک عمومی `mahsanet/MahsaFreeConfig` (شاخه‌های `mci` و
  `mtn`) در <https://github.com/mahsanet/MahsaFreeConfig>.
- **OpenRay** — <https://github.com/sakha1370/OpenRay>
- **V2RayRoot** — <https://github.com/V2RayRoot/V2RayConfig>
- **Multi-Proxy Config Fetcher** — <https://github.com/4n0nymou3/multi-proxy-config-fetcher>
- **Kingo VPN** — <https://github.com/kingowow/Kingo-vpn>
- **V2ray-Collector** — <https://github.com/MohammadBahemmat/V2ray-Collector>
- **Free-v2ray-Configs** — <https://github.com/0xRadikal/Free-v2ray-Configs>
- **TGConfeX** — <https://github.com/fifthidea/TGConfeX>
- **Automate-V2ray-Config-Collector** — <https://github.com/Idolvpn/Automate-V2ray-Config-Collector>
- **V2RayAggregator** — <https://github.com/mahdibland/V2RayAggregator>
- **Pawdroid/Free-servers** — <https://github.com/Pawdroid/Free-servers>
- **mfuu/v2ray** — <https://github.com/mfuu/v2ray>
- **ALIILAPRO/v2rayNG-Config** — <https://github.com/ALIILAPRO/v2rayNG-Config>
- کانال‌های عمومی تلگرام (`Farah_VPN`، `ConfigsHUB`، `GalaxyMVPN` و کانال‌های دلخواه
  کاربر) از طریق `t.me/s/...` و آینهٔ RSS `tg.i-c-a.su`.

**سرویس‌های بدون هستهٔ متن‌باز قابل جاسازی:** Argo VPN، Mask VPN و Mami VPN متن‌باز
نیستند و هسته/API عمومی قابل جاسازی ندارند؛ SV VPN فقط کانفیگ‌ها و اشتراک‌های واقعی
واردشده توسط کاربر را با sing-box اجرا می‌کند. Lantern اما در SV VPN 1.6.0 با هستهٔ متن‌باز
Radiance (GPL-3.0) داخل برنامه اجرا می‌شود.

## فایل‌های این پوشه

- `aether-LICENSE.txt` — متن GNU Affero General Public License v3 (Aether)
- `lyrebird-LICENSE-GPL3.txt` — متن GNU General Public License v3 (lyrebird)
- `lyrebird-LICENSE.txt` — مجوز BSD-3-Clause (Tor Project / lyrebird)
- `lyrebird-THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث lyrebird
- `psiphon-tunnel-core-LICENSE.txt` — متن GPL-3.0 برای psiphon-tunnel-core
- `psiphon-tunnel-core-THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث Psiphon
- `THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث Aether و کتابخانه‌های Rust/Go همراه آن
- `MPL-2.0.txt` — متن Mozilla Public License 2.0 (اعلان Geph 5 و SDK URnetwork)
- `ISC.txt` — متن ISC License (کتابخانه‌های سطح پایین Geph 5)
- `lyrebird-LICENSE-GPL3.txt` — متن کامل GNU General Public License v3 (lyrebird و Radiance/Lantern)

این فایل‌های اجرایی (Aether، psiphon-tunnel-core، lyrebird، Geph، URnetwork و Lantern) در
مخزن گیت ذخیره نمی‌شوند؛ تسک‌های Gradle با نام‌های `prepareAetherCore`، `prepareGephCore`،
`prepareUrnetworkCore` و `prepareLanternCore` آن‌ها را از انتشارهای رسمی/commitهای ثابت
دریافت یا با Go/NDK می‌سازند و داخل APK یکپارچه قرار می‌دهند. کد منبع همهٔ هسته‌های بالا
از لینک‌های جدول در دسترس است.
