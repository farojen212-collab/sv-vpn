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

فایل‌های این پوشه:

- `aether-LICENSE.txt` — متن GNU Affero General Public License v3 (Aether)
- `lyrebird-LICENSE-GPL3.txt` — متن GNU General Public License v3 (lyrebird)
- `lyrebird-LICENSE.txt` — مجوز BSD-3-Clause (Tor Project / lyrebird)
- `lyrebird-THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث lyrebird
- `psiphon-tunnel-core-LICENSE.txt` — متن GPL-3.0 برای psiphon-tunnel-core
- `psiphon-tunnel-core-THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث Psiphon
- `THIRD-PARTY-NOTICES.txt` — اعلان‌های شخص ثالث Aether و کتابخانه‌های Rust/Go همراه آن

این فایل‌های اجرایی (Aether، psiphon-tunnel-core و lyrebird) در مخزن گیت ذخیره نمی‌شوند؛
تسک Gradle با نام `prepareAetherCore` آن‌ها را از انتشار رسمی
<https://github.com/CluvexStudio/Aether/releases/tag/v2.5.0> دریافت و پس از بررسی SHA-256
داخل APK قرار می‌دهد. کد منبع Aether و هسته‌های بالا از لینک‌های جدول در دسترس است.
