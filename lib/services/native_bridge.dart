import 'package:flutter/services.dart';

/// Bridge to the small Kotlin helper in MainActivity (launching installed
/// apps / store pages, checking package visibility, app version, ABI,
/// installing downloaded APK updates, the embedded cores and the URnetwork
/// account).
class NativeBridge {
  NativeBridge._();

  static const _channel = MethodChannel('com.takwan.takvpn/native');

  static Future<bool> isInstalled(String package) async {
    if (package.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('isInstalled', {
            'package': package,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Opens [package] (or [altPackage]) if installed, otherwise the Play Store
  /// page. Returns `'app'` or `'store'`.
  static Future<String> openApp({
    required String package,
    String? altPackage,
    String? fallbackPackage,
  }) async {
    try {
      return await _channel.invokeMethod<String>('openApp', {
            'package': package,
            'altPackage': altPackage,
            'fallbackPackage': fallbackPackage ?? package,
          }) ??
          'store';
    } on PlatformException {
      return 'none';
    } on MissingPluginException {
      return 'none';
    }
  }

  static Future<bool> openUrl(String url) async {
    try {
      return await _channel.invokeMethod<bool>('openUrl', {'url': url}) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Opens Android's share sheet with plain [text] (used to export logs).
  static Future<bool> shareText(
    String text, {
    String subject = 'SV VPN',
  }) async {
    if (text.trim().isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('shareText', {
            'text': text,
            'subject': subject,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Installed app version: `{versionCode: int, versionName: String}`.
  /// `versionCode` is the base version from pubspec (without the per-ABI
  /// split offset), so it can be compared with `update.json`.
  static Future<Map<String, dynamic>?> getAppVersion() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('getAppVersion');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Primary ABI of this device, e.g. `arm64-v8a`.
  static Future<String?> getAbi() async {
    try {
      return await _channel.invokeMethod<String>('getAbi');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Absolute path where the downloaded update APK should be stored.
  static Future<String?> getUpdateFilePath() async {
    try {
      return await _channel.invokeMethod<String>('prepareUpdateFile');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Whether SV VPN is currently allowed to install APK packages.
  static Future<bool> canInstallPackages() async {
    try {
      return await _channel.invokeMethod<bool>('canInstallPackages') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Verifies and launches the Android package installer for [path].
  /// Returns `'started'`, `'permission'` (settings opened), `'hash_mismatch'`,
  /// `'invalid_apk'`, `'not_newer'`, `'signature_mismatch'` or `'error:...'`.
  static Future<String> installUpdate({
    required String path,
    String? sha256,
  }) async {
    try {
      return await _channel.invokeMethod<String>('installUpdate', {
            'path': path,
            if (sha256 != null && sha256.isNotEmpty) 'sha256': sha256,
          }) ??
          'error:empty_result';
    } on PlatformException catch (e) {
      return 'error:${e.message ?? e.code}';
    } on MissingPluginException {
      return 'error:missing_plugin';
    }
  }

  /// Active network snapshot for Internet Radar. Contains only coarse facts:
  /// `online`, `netType` (`wifi`/`cell`/`ethernet`/`other`), `operator` (mobile
  /// only), `metered`, `validated`, `captive`, `privateDns`, `hasV4`, `hasV6`
  /// and `vpnActive`. No SSID, IP address or resolver answer is returned.
  static Future<Map<String, dynamic>?> networkInfo() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('networkInfo');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Launchable apps installed on the device as
  /// `[{package: String, label: String}]`, used by the per-app split-tunnel
  /// picker. Returns an empty list when unavailable.
  static Future<List<Map<String, String>>> listApps() async {
    try {
      final raw = await _channel.invokeListMethod<dynamic>('listApps');
      if (raw == null) return const [];
      final out = <Map<String, String>>[];
      for (final item in raw) {
        if (item is Map) {
          final pkg = item['package']?.toString() ?? '';
          if (pkg.isEmpty) continue;
          out.add({
            'package': pkg,
            'label': item['label']?.toString() ?? pkg,
          });
        }
      }
      return out;
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Snapshot of the embedded cores (WARP / Psiphon / Tor): availability per
  /// kind, current phase (`idle`, `starting`, `ready`, `error`), kind, port,
  /// progress percent, error code, and the bounded log tail.
  static Future<Map<String, dynamic>?> embeddedStatus() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('embeddedStatus');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Spawns the embedded core [kind] (`warp`, `psiphon`, `tor`, `geph`,
  /// `urnetwork` or `lantern`). Returns the initial status map (`ok` tells
  /// whether the process started). Optional [options] are forwarded to the
  /// native side (e.g. `scan`, `protocol` and `ip` for WARP, `torCountry`).
  static Future<Map<String, dynamic>?> embeddedStart(
    String kind, {
    Map<String, dynamic>? options,
  }) async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('embeddedStart', {
        'kind': kind,
        if (options != null && options.isNotEmpty) 'options': options,
      });
    } on PlatformException catch (e) {
      return {
        'ok': false,
        'phase': 'error',
        'error': 'error:${e.message ?? e.code}',
      };
    } on MissingPluginException {
      return {'ok': false, 'phase': 'error', 'error': 'missing_plugin'};
    }
  }

  /// Stops the embedded core and returns the final (idle) status map.
  static Future<Map<String, dynamic>?> embeddedStop() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>('embeddedStop');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// URnetwork account state: `{hasAccount: bool, name: String?, seedAvailable: bool}`.
  static Future<Map<String, dynamic>?> urnetworkAccountInfo() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>(
        'urnetworkAccountInfo',
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// The recovery phrase saved on this phone for the URnetwork account, if any.
  static Future<String?> urnetworkSeed() async {
    try {
      final seed = await _channel.invokeMethod<String>('urnetworkSeed');
      if (seed == null || seed.trim().isEmpty) return null;
      return seed.trim();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Creates an instant URnetwork account. Call only after the user accepted
  /// URnetwork's terms. Returns `{ok, name, seed}` or `{ok: false, error}`.
  static Future<Map<String, dynamic>> urnetworkCreateAccount() async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>(
            'urnetworkCreateAccount',
          ) ??
          {
            'ok': false,
            'error': 'ساخت حساب URnetwork کامل نشد.',
          };
    } on PlatformException catch (e) {
      return {
        'ok': false,
        'error': e.message ?? 'ساخت حساب URnetwork کامل نشد.',
      };
    } on MissingPluginException {
      return {'ok': false, 'error': 'missing_plugin'};
    }
  }

  /// Signs in with a URnetwork recovery phrase. Returns `{ok, name}` or
  /// `{ok: false, error}`.
  static Future<Map<String, dynamic>> urnetworkRestoreAccount(
    String phrase,
  ) async {
    try {
      return await _channel.invokeMapMethod<String, dynamic>(
            'urnetworkRestoreAccount',
            {'phrase': phrase},
          ) ??
          {
            'ok': false,
            'error': 'ورود با عبارت بازیابی کامل نشد.',
          };
    } on PlatformException catch (e) {
      return {
        'ok': false,
        'error': e.message ?? 'ورود با عبارت بازیابی کامل نشد.',
      };
    } on MissingPluginException {
      return {'ok': false, 'error': 'missing_plugin'};
    }
  }

  /// Returns the text shared into SV VPN (Android share sheet) and clears it.
  static Future<String?> consumeSharedText() async {
    try {
      return await _channel.invokeMethod<String>('consumeSharedText');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Registers [listener] to be called when a new text is shared while the app
  /// is already running. Temporary handler for the native channel.
  static void setSharedTextListener(void Function()? listener) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onSharedText') {
        listener?.call();
      }
      return null;
    });
  }
}
