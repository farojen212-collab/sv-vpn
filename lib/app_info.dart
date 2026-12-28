/// Central app metadata, contact details and update endpoints.
///
/// Keep [kAppVersionName] / [kAppVersionCode] in sync with `pubspec.yaml`.
/// The installed version is also read from Android at runtime, so the update
/// check always compares against the real installed version.
const String kAppName = 'SV VPN';
const String kAppVersionName = '1.4.0';

/// Base versionCode from `pubspec.yaml`. 1.3.0 used 1000 so builds made by the
/// earlier updater (which decoded raw split-per-abi codes as `raw / 1000`) could
/// still validate and install that release in place; every later release uses
/// 1001, 1002, ... so installed 1.3.0+ devices see it as newer.
const int kAppVersionCode = 1001;

/// Contact developer.
const String kContactEmail = 'farojen212@gmail.com';
const String kTelegramUsername = 'Sinasrcv';
const String kTelegramUrl = 'https://t.me/Sinasrcv';

/// GitHub repository that hosts the update manifest and release APKs.
/// It must stay public so the app can check/download updates without a token.
const String kGithubRepo = 'farojen212-collab/sv-vpn';
const String kGithubRepoUrl = 'https://github.com/$kGithubRepo';
const String kUpdateManifestName = 'update.json';

/// Mirrors tried in order when checking for a new version.
/// `gh-proxy.com` is first because GitHub is slow/blocked on some networks
/// (including Iran); the official URLs stay as fallbacks.
List<String> get kUpdateManifestUrls => [
      'https://gh-proxy.com/https://github.com/$kGithubRepo/releases/latest/download/$kUpdateManifestName',
      'https://github.com/$kGithubRepo/releases/latest/download/$kUpdateManifestName',
      'https://raw.githubusercontent.com/$kGithubRepo/main/$kUpdateManifestName',
      'https://cdn.jsdelivr.net/gh/$kGithubRepo@main/$kUpdateManifestName',
    ];
