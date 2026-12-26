import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app_info.dart';
import 'native_bridge.dart';

/// Update manifest published with each GitHub release (`update.json`).
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.versionCode,
    required this.versionName,
    required this.changelog,
    required this.apkUrls,
    required this.sha256,
    this.publishedAt,
  });

  /// Base version code from `pubspec.yaml` (e.g. 3 for `1.2.0+3`).
  final int versionCode;
  final String versionName;
  final String changelog;

  /// APK download URL per Android ABI (`arm64-v8a`, `armeabi-v7a`, `x86_64`).
  final Map<String, String> apkUrls;

  /// Optional SHA-256 of each APK, keyed by ABI.
  final Map<String, String> sha256;
  final String? publishedAt;

  String? urlForAbi(String abi) {
    final key = abi.trim();
    if (key.isNotEmpty && apkUrls[key] != null) return apkUrls[key];
    if (apkUrls['default'] != null) return apkUrls['default'];
    if (apkUrls.length == 1) return apkUrls.values.first;
    return null;
  }

  String? shaForAbi(String abi) {
    final key = abi.trim();
    if (key.isNotEmpty && sha256[key] != null) return sha256[key];
    if (sha256['default'] != null) return sha256['default'];
    if (sha256.length == 1) return sha256.values.first;
    return null;
  }

  factory AppUpdateInfo.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      if (value is String) return int.tryParse(value.trim()) ?? 0;
      return 0;
    }

    final urls = <String, String>{};
    final rawUrls = json['apkUrls'];
    if (rawUrls is Map) {
      rawUrls.forEach((key, value) {
        if (value is String && value.trim().isNotEmpty) {
          urls[key.toString()] = value.trim();
        }
      });
    }
    final singleUrl = json['apkUrl'];
    if (singleUrl is String && singleUrl.trim().isNotEmpty) {
      urls.putIfAbsent('default', () => singleUrl.trim());
    }

    final hashes = <String, String>{};
    final rawHashes = json['sha256'];
    if (rawHashes is Map) {
      rawHashes.forEach((key, value) {
        if (value is String && value.trim().isNotEmpty) {
          hashes[key.toString()] = value.trim();
        }
      });
    }
    final singleHash = json['apkSha256'];
    if (singleHash is String && singleHash.trim().isNotEmpty) {
      hashes.putIfAbsent('default', () => singleHash.trim());
    }

    return AppUpdateInfo(
      versionCode: parseInt(json['versionCode']),
      versionName: (json['versionName'] ?? '').toString().trim(),
      changelog: (json['changelog'] ?? '').toString().trim(),
      apkUrls: urls,
      sha256: hashes,
      publishedAt: json['publishedAt']?.toString(),
    );
  }
}

class _UpdateCancelled implements Exception {
  const _UpdateCancelled();
}

/// Checks GitHub Releases for a newer TakVPN version, downloads the matching
/// APK and hands it to Android's package installer (in-place update).
class UpdateService extends ChangeNotifier {
  static const _prefsLastCheck = 'update_last_check_ms';
  static const _autoCheckInterval = Duration(minutes: 15);

  SharedPreferences? _prefs;
  AppUpdateInfo? _available;
  bool _checking = false;
  bool _downloading = false;
  bool _installing = false;
  bool _cancelled = false;
  bool _disposed = false;
  HttpClient? _client;
  double? _progress;
  int _received = 0;
  int _total = 0;
  String? _error;
  String? _message;
  int? _dismissedVersionCode;
  int? _currentVersionCode;
  String _currentVersionName = kAppVersionName;
  String _abi = '';
  DateTime? _lastCheck;
  DateTime? _lastAttempt;
  String? _pendingInstallPath;
  String? _pendingInstallSha;

  AppUpdateInfo? get availableUpdate => _available;
  bool get isChecking => _checking;
  bool get isDownloading => _downloading;
  bool get isInstalling => _installing;
  double? get progress => _progress;
  int get receivedBytes => _received;
  int get totalBytes => _total;
  String? get error => _error;
  String? get message => _message;
  int get currentVersionCode => _currentVersionCode ?? kAppVersionCode;
  String get currentVersionName => _currentVersionName;
  String get abi => _abi;

  /// Whether the home-screen banner should be visible.
  bool get showBanner {
    final info = _available;
    if (info == null) return false;
    if (_dismissedVersionCode == info.versionCode) return false;
    return true;
  }

  Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final ms = _prefs?.getInt(_prefsLastCheck);
      if (ms != null && ms > 0) {
        _lastCheck = DateTime.fromMillisecondsSinceEpoch(ms);
      }
    } catch (_) {
      // Best effort; update checking still works without persistence.
    }
    try {
      final version = await NativeBridge.getAppVersion();
      if (version != null) {
        final code = version['versionCode'];
        if (code is int) _currentVersionCode = code;
        final name = version['versionName'];
        if (name is String && name.trim().isNotEmpty) {
          _currentVersionName = name.trim();
        }
      }
      final abi = await NativeBridge.getAbi();
      if (abi != null) _abi = abi;
    } catch (_) {}
    _notify();
  }

  /// Checks the manifest for a newer version. Auto checks are throttled and
  /// silent on network errors; [manual] checks always run and report status.
  Future<void> checkForUpdate({bool manual = false}) async {
    if (_disposed || _checking || _downloading || _installing) return;
    final now = DateTime.now();
    if (!manual) {
      if (_lastCheck != null &&
          now.difference(_lastCheck!) < _autoCheckInterval) {
        return;
      }
      if (_lastAttempt != null &&
          now.difference(_lastAttempt!) < const Duration(minutes: 2)) {
        return;
      }
    }
    _checking = true;
    _lastAttempt = now;
    if (manual) {
      _error = null;
      _message = null;
    }
    _notify();
    try {
      final info = await _fetchManifest();
      if (_disposed) return;
      if (info == null) {
        if (manual) {
          _error = 'بررسی به‌روزرسانی ناموفق بود. اتصال اینترنت را بررسی کن.';
        }
      } else {
        _lastCheck = now;
        _lastAttempt = null;
        unawaited(_saveLastCheck(now));
        if (info.versionCode > currentVersionCode) {
          _available = info;
          _error = null;
          if (manual) {
            _message = 'نسخهٔ جدید ${info.versionName} در دسترس است.';
          }
        } else {
          _available = null;
          _error = null;
          if (manual) {
            _message = 'برنامه به‌روز است (نسخهٔ $currentVersionName).';
          }
        }
      }
    } catch (e) {
      if (manual) {
        _error = 'بررسی به‌روزرسانی ناموفق بود: $e';
      }
    } finally {
      _checking = false;
      _notify();
    }
  }

  /// Called when the app returns to the foreground. If the user was sent to
  /// grant the "install unknown apps" permission, continue installing as soon
  /// as the permission is granted.
  Future<void> onAppResumed() async {
    if (_disposed || _downloading || _installing || _checking) return;
    final path = _pendingInstallPath;
    if (path == null) return;
    final allowed = await NativeBridge.canInstallPackages();
    if (!allowed || _disposed) return;
    if (!await File(path).exists()) {
      _pendingInstallPath = null;
      _pendingInstallSha = null;
      _error = 'فایل آپدیت پیدا نشد؛ دوباره دانلود کن.';
      _notify();
      return;
    }
    await _installDownloaded(path, _pendingInstallSha);
  }

  Future<void> _saveLastCheck(DateTime time) async {
    try {
      await _prefs?.setInt(_prefsLastCheck, time.millisecondsSinceEpoch);
    } catch (_) {}
  }

  Future<AppUpdateInfo?> _fetchManifest() async {
    Object? lastError;
    for (final baseUrl in kUpdateManifestUrls) {
      final sep = baseUrl.contains('?') ? '&' : '?';
      final url = '$baseUrl${sep}t=${DateTime.now().millisecondsSinceEpoch}';
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 6);
      try {
        final req = await client
            .getUrl(Uri.parse(url))
            .timeout(const Duration(seconds: 8));
        req.followRedirects = true;
        req.maxRedirects = 8;
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'TakVPN/$_currentVersionName',
        );
        req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
        final resp = await req.close().timeout(const Duration(seconds: 8));
        if (resp.statusCode != HttpStatus.ok) {
          await resp.drain<void>();
          throw HttpException('HTTP ${resp.statusCode}');
        }
        final body = await resp
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 8));
        if (body.length > 128 * 1024) {
          throw const FormatException('manifest too large');
        }
        final decoded = jsonDecode(body);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('invalid manifest');
        }
        final info = AppUpdateInfo.fromJson(decoded);
        if (info.versionCode <= 0 || info.apkUrls.isEmpty) {
          throw const FormatException('invalid manifest');
        }
        return info;
      } catch (e) {
        lastError = e;
      } finally {
        client.close(force: true);
      }
    }
    if (lastError != null) {
      debugPrint('TakVPN update check failed: $lastError');
    }
    return null;
  }

  /// Downloads the APK for this device's ABI (with mirror fallback and
  /// SHA-256 verification) and opens the Android installer.
  Future<void> downloadAndInstall() async {
    final info = _available;
    if (info == null || _downloading || _installing) return;
    _error = null;
    _message = null;
    if (_abi.isEmpty) {
      _abi = await NativeBridge.getAbi() ?? '';
    }
    final url = info.urlForAbi(_abi);
    if (url == null || url.isEmpty) {
      _error =
          'برای معماری این دستگاه (${_abi.isEmpty ? 'نامشخص' : _abi}) فایل آپدیت موجود نیست.';
      _notify();
      return;
    }
    final expectedSha = info.shaForAbi(_abi);
    final path = await NativeBridge.getUpdateFilePath();
    if (path == null) {
      _error = 'مسیر ذخیرهٔ آپدیت در دسترس نیست.';
      _notify();
      return;
    }

    _downloading = true;
    _cancelled = false;
    _pendingInstallPath = null;
    _pendingInstallSha = null;
    _progress = 0;
    _received = 0;
    _total = 0;
    _notify();
    try {
      // Reuse a previously downloaded file if it still matches the manifest.
      final existing = File(path);
      if (await existing.exists() &&
          expectedSha != null &&
          expectedSha.isNotEmpty) {
        try {
          final hash = await _sha256File(existing);
          if (hash.toLowerCase() == expectedSha.toLowerCase()) {
            _downloading = false;
            _progress = null;
            _notify();
            await _installDownloaded(path, expectedSha);
            return;
          }
        } catch (_) {}
      }

      final ok = await _downloadFromCandidates(url, path, expectedSha);
      _downloading = false;
      _progress = null;
      _client = null;
      if (ok) {
        _notify();
        await _installDownloaded(path, expectedSha);
      } else if (_cancelled) {
        _cancelled = false;
        _message = 'دانلود لغو شد.';
        _notify();
      } else {
        _error ??= 'دانلود آپدیت ناموفق بود.';
        _notify();
      }
    } finally {
      _client?.close(force: true);
      _client = null;
      if (_downloading) {
        _downloading = false;
        _progress = null;
        _notify();
      }
    }
  }

  List<String> _downloadCandidates(String url) {
    final out = <String>[];
    final uri = Uri.tryParse(url);
    if (uri != null &&
        (uri.host == 'github.com' || uri.host == 'raw.githubusercontent.com')) {
      out.add('https://gh-proxy.com/$url');
    }
    out.add(url);
    return out.toSet().toList();
  }

  Future<bool> _downloadFromCandidates(
    String url,
    String path,
    String? expectedSha,
  ) async {
    Object? lastError;
    for (final candidate in _downloadCandidates(url)) {
      if (_cancelled) return false;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8);
      _client = client;
      IOSink? sink;
      final part = File('$path.part');
      try {
        try {
          if (await part.exists()) await part.delete();
        } catch (_) {}
        final req = await client
            .getUrl(Uri.parse(candidate))
            .timeout(const Duration(seconds: 10));
        req.followRedirects = true;
        req.maxRedirects = 8;
        req.headers.set(
          HttpHeaders.userAgentHeader,
          'TakVPN-Updater/$_currentVersionName',
        );
        final resp = await req.close().timeout(const Duration(seconds: 20));
        if (resp.statusCode != HttpStatus.ok) {
          await resp.drain<void>();
          throw HttpException('HTTP ${resp.statusCode}');
        }
        _total = resp.contentLength > 0 ? resp.contentLength : 0;
        _received = 0;
        _progress = _total > 0 ? 0 : null;
        _notify();
        sink = part.openWrite();
        var lastNotify = DateTime.now();
        await for (final chunk in resp.timeout(const Duration(seconds: 25))) {
          if (_cancelled) throw const _UpdateCancelled();
          sink.add(chunk);
          _received += chunk.length;
          if (_total > 0) {
            _progress = (_received / _total).clamp(0.0, 1.0).toDouble();
          }
          final now = DateTime.now();
          if (now.difference(lastNotify).inMilliseconds >= 120) {
            lastNotify = now;
            _notify();
          }
        }
        await sink.flush();
        await sink.close();
        sink = null;
        if (_cancelled) throw const _UpdateCancelled();
        final target = File(path);
        if (await target.exists()) await target.delete();
        await part.rename(path);
        if (expectedSha != null && expectedSha.isNotEmpty) {
          final actual = await _sha256File(target);
          if (actual.toLowerCase() != expectedSha.toLowerCase()) {
            try {
              await target.delete();
            } catch (_) {}
            throw const FormatException('checksum mismatch');
          }
        }
        client.close(force: true);
        if (identical(_client, client)) _client = null;
        return true;
      } on _UpdateCancelled {
        try {
          await sink?.close();
        } catch (_) {}
        try {
          if (await part.exists()) await part.delete();
        } catch (_) {}
        client.close(force: true);
        if (identical(_client, client)) _client = null;
        return false;
      } catch (e) {
        lastError = e;
        try {
          await sink?.close();
        } catch (_) {}
        try {
          if (await part.exists()) await part.delete();
        } catch (_) {}
      } finally {
        client.close(force: true);
        if (identical(_client, client)) _client = null;
      }
    }
    if (!_cancelled) {
      _error = 'دانلود آپدیت ناموفق بود: ${_friendlyError(lastError)}';
    }
    return false;
  }

  String _friendlyError(Object? error) {
    if (error == null) return 'خطای نامشخص';
    if (error is TimeoutException) {
      return 'اتصال به سرور دانلود قطع شد.';
    }
    if (error is SocketException || error is HttpException) {
      return 'خطای شبکه در دانلود آپدیت.';
    }
    if (error is FormatException && error.message == 'checksum mismatch') {
      return 'فایل دانلودشده با checksum نسخه هم‌خوانی ندارد.';
    }
    final text = error.toString();
    return text.length > 160 ? '${text.substring(0, 160)}…' : text;
  }

  Future<String> _sha256File(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    final sb = StringBuffer();
    for (final b in digest.bytes) {
      sb.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  Future<void> _installDownloaded(String path, String? sha) async {
    _installing = true;
    _error = null;
    _message = null;
    _notify();
    try {
      final result = await NativeBridge.installUpdate(path: path, sha256: sha);
      if (result != 'permission') {
        _pendingInstallPath = null;
        _pendingInstallSha = null;
      }
      if (result == 'started') {
        _message = 'نصب‌کننده باز شد؛ برای تکمیل به‌روزرسانی روی «نصب» بزن.';
      } else if (result == 'permission') {
        _pendingInstallPath = path;
        _pendingInstallSha = sha;
        _message =
            'اجازهٔ «نصب برنامه‌های ناشناس» را به TakVPN بده؛ بعد از برگشت به برنامه، نصب ادامه پیدا می‌کند.';
      } else if (result == 'hash_mismatch') {
        _error = 'فایل دانلودشده سالم نیست (checksum mismatch). دوباره تلاش کن.';
        await _deleteQuietly(path);
      } else if (result == 'invalid_apk') {
        _error = 'فایل آپدیت معتبر نیست.';
        await _deleteQuietly(path);
      } else if (result == 'not_newer') {
        _error = 'این فایل نسخهٔ جدیدتری نسبت به نسخهٔ نصب‌شده نیست.';
      } else if (result == 'signature_mismatch') {
        _error =
            'امضای این فایل با نسخهٔ نصب‌شده فرق دارد و نمی‌شود آن را روی نسخهٔ فعلی نصب کرد.';
      } else if (result.startsWith('error:')) {
        _error = 'باز کردن نصب‌کننده ناموفق بود: ${result.substring(6)}';
      } else {
        _error = 'نصب آپدیت ناموفق بود ($result).';
      }
    } catch (e) {
      _error = 'نصب آپدیت ناموفق بود: $e';
    } finally {
      _installing = false;
      _notify();
    }
  }

  Future<void> _deleteQuietly(String path) async {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  void cancelDownload() {
    if (!_downloading) return;
    _cancelled = true;
    _client?.close(force: true);
    _notify();
  }

  void dismissBanner() {
    _dismissedVersionCode = _available?.versionCode;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelled = true;
    _client?.close(force: true);
    super.dispose();
  }
}
