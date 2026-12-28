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

## اعلان و اعتبار MLM VPN (بند ۷ مجوز GPLv3)

رابط کاربری SV VPN (صفحهٔ اصلی، ناوبری شناور، کارت‌های هسته و چیدمان خدمات) با الهام و
اقتباس از پروژهٔ **MLM VPN** بازطراحی شده و پل Geph نیز از کد آن اقتباس شده است. طبق شرط
اعتبارسنجی (attribution) پروژهٔ MLM VPN در بند ۷ مجوز GPLv3:

> **Original developer: mlmvpn** — <https://github.com/mlmvpn> —
> <https://github.com/mlmvpn/mlmvpn_android>

این اعتبار در README، بخش «درباره SV VPN» داخل برنامه و سرآیند فایل‌های اقتباسی نیز
آمده است.

## منابع کانفیگ رایگان

SV VPN هیچ کانفیگ یا سرور رایگانی را جعل نمی‌کند. کانفیگ‌ها هنگام «بروزرسانی» از منابع
عمومی زیر دریافت، با تست واقعی HTTP آزمایش و فقط موارد سالم ذخیره می‌شوند. کد این منابع
در برنامه قرار ندارد و فقط نشانی عمومی آن‌ها خوانده می‌شود:

- **Outline / Shadowmere** — API زندهٔ <https://shadowmere.xyz/api/proxies/> و یک
  snapshot از ۱۸۶ کلید `ss://` فعال که در `assets/free/shadowmere_seed.json` به‌عنوان
  منبع آفلاین/جایگزین برای شبکه‌هایی که API در آن‌ها فیلتر است نگهداری می‌شود. کلیدهای
  Shadowsocks دادهٔ عمومی هستند و ممکن است ناپایدار یا ناشناس باشند.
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
واردشده توسط کاربر را با sing-box اجرا می‌کند. Lantern نیز هستهٔ پروکسی قابل ساخت برای
اندروید منتشر نکرده و کد اختصاصی نسخه‌های قبلی در دسترس نیست؛ بنابراین فقط میان‌بر اپ
رسمی آن در برنامه قرار دارد.

## فایل‌های این پوشه

- `aether-LICENSE.txt` — متن GNU Affero General Public License v3 (Aether)
- `lyrebird-LICENSE-GPL3.txt` — متن GNU General Public License v3 (lyrebird)
- `lyrebird-LICENSE.txt` — مجوز BSD-3-Clause (Tor Project / lyrebird)
- `lyrebird-THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث lyrebird
- `psiphon-tunnel-core-LICENSE.txt` — متن GPL-3.0 برای psiphon-tunnel-core
- `psiphon-tunnel-core-THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث Psiphon
- `THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث Aether و کتابخانه‌های Rust/Go همراه آن
- `MPL-2.0.txt` — متن Mozilla Public License 2.0 (اعلان Geph 5)
- `ISC.txt` — متن ISC License (کتابخانه‌های سطح پایین Geph 5)

این فایل‌های اجرایی (Aether، psiphon-tunnel-core، lyrebird و Geph) در مخزن گیت ذخیره
نمی‌شوند؛ تسک‌های Gradle با نام‌های `prepareAetherCore` و `prepareGephCore` آن‌ها را از
انتشارهای رسمی دریافت و پس از بررسی SHA-256 داخل APK یکپارچه قرار می‌دهند. کد منبع
همهٔ هسته‌های بالا از لینک‌های جدول در دسترس است.
