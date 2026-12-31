/// Central app metadata, contact details and update endpoints.
///
/// Keep [kAppVersionName] / [kAppVersionCode] in sync with `pubspec.yaml`.
/// The installed version is also read from Android at runtime, so the update
/// check always compares against the real installed version.
const String kAppName = 'SV VPN';
const String kAppVersionName = '1.8.0';

/// Version code from `pubspec.yaml`, published as `update.json.versionCode`.
///
/// 1.3.0–1.4.1 were split-per-abi builds: Flutter added +1000/+2000/+4000 to
/// the ABI-specific APKs (1.4.1+1002 was raw 2002/3002/5002), and older
/// clients normalised those raw codes back to the pubspec base code. Starting
/// with 1.5.0 a single universal APK is shipped without ABI offsets; its raw
/// versionCode must exceed the largest legacy split code (5002) so Android
/// accepts it as an in-place upgrade on every device, hence the 6000+ range
/// (1.5.0+6003, 1.6.0+6004, 1.7.0+6005, 1.7.1+6006, 1.8.0+6007). See `MainActivity.baseVersionCode`.
const int kAppVersionCode = 6007;

/// Contact developer.
const String kContactEmail = 'farojen212@gmail.com';
const String kTelegramUsername = 'Sinasrcv';
const String kTelegramUrl = 'https://t.me/Sinasrcv';

/// GitHub repository that hosts the update manifest and release APKs.
/// It must stay public so the app can check/download updates without a token.
const String kGithubRepo = 'farojen212-collab/sv-vpn';
const String kGithubRepoUrl = 'https://github.com/$kGithubRepo';
const String kUpdateManifestName = 'update.json';

/// Upstream project whose GPL-3.0 bridge design and reference sources were
/// adapted for SV VPN's embedded Geph, URnetwork and Lantern engines, as
/// required by its GPLv3 Section 7(b) attribution term.
const String kMlmVpnName = 'MLM VPN (mlmvpn)';
const String kMlmVpnUrl = 'https://github.com/mlmvpn';
const String kMlmVpnRepoUrl = 'https://github.com/mlmvpn/mlmvpn_android';

/// Mirrors tried in order when checking for a new version.
/// `gh-proxy.com` is first because GitHub is slow/blocked on some networks
/// (including Iran); the official URLs stay as fallbacks.
List<String> get kUpdateManifestUrls => [
      'https://gh-proxy.com/https://github.com/$kGithubRepo/releases/latest/download/$kUpdateManifestName',
      'https://github.com/$kGithubRepo/releases/latest/download/$kUpdateManifestName',
      'https://raw.githubusercontent.com/$kGithubRepo/main/$kUpdateManifestName',
      'https://cdn.jsdelivr.net/gh/$kGithubRepo@main/$kUpdateManifestName',
    ];
