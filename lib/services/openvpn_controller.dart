import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:openvpn_flutter/openvpn_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A saved `.ovpn` profile (stored locally on the device).
class OvpnProfile {
  const OvpnProfile({
    required this.id,
    required this.name,
    required this.config,
    this.username = '',
    this.password = '',
    this.privateKeyPassword = '',
  });

  final String id;
  final String name;
  final String config;
  final String username;
  final String password;
  final String privateKeyPassword;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'config': config,
        'username': username,
        'password': password,
        'privateKeyPassword': privateKeyPassword,
      };

  factory OvpnProfile.fromJson(Map<String, dynamic> json) => OvpnProfile(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? 'OpenVPN',
        config: json['config'] as String? ?? '',
        username: json['username'] as String? ?? '',
        password: json['password'] as String? ?? '',
        privateKeyPassword: json['privateKeyPassword'] as String? ?? '',
      );
}

/// Owns the real OpenVPN engine (ics-openvpn / OpenVPN 2.7 on Android).
class OpenVpnController extends ChangeNotifier {
  static const _prefsKey = 'takvpn_ovpn_profiles_v1';
  static const _lastProfileKey = 'takvpn_ovpn_last_profile_v1';
  String? _lastProfileId;

  OpenVPN? _engine;
  StreamSubscription<VPNStage>? _stageSub;
  StreamSubscription<VpnStatus>? _statusSub;
  StreamSubscription<VpnLog>? _logSub;

  bool ready = false;
  VPNStage stage = VPNStage.disconnected;
  VpnStatus status = VpnStatus.empty();
  String? error;
  final List<String> logs = [];
  List<OvpnProfile> profiles = [];
  String? activeProfileId;
  String? _connectingProfileId;

  bool get isConnected => stage.isConnected;
  bool get isConnecting => stage.isConnecting;
  bool get isActive => isConnected || isConnecting;

  OvpnProfile? get activeProfile {
    final id = activeProfileId;
    if (id == null) return null;
    for (final p in profiles) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> init() async {
    await _loadProfiles();
    try {
      final engine = OpenVPN();
      _engine = engine;
      _stageSub = engine.stageStream.listen(_onStage);
      _statusSub = engine.statusStream.listen(_onStatus);
      _logSub = engine.logStream.listen(_onLog);
      await engine.initialize(
        localizedDescription: 'SV VPN - OpenVPN',
        disconnectOnTaskRemoved: true,
        lastStage: _onStage,
        lastStatus: _onStatus,
      );
      ready = true;
    } catch (e) {
      error = 'راهاندازی OpenVPN ناموفق بود: $e';
    }
    notifyListeners();
  }

  void _onStage(VPNStage s) {
    stage = s;
    if (s.isConnected) {
      error = null;
      if (_connectingProfileId != null) {
        activeProfileId = _connectingProfileId;
        _connectingProfileId = null;
      } else {
        // App reopened while a previously started profile was still connected.
        activeProfileId ??= _lastProfileId;
      }
    } else if (s == VPNStage.denied) {
      error = 'دسترسی VPN داده نشد.';
      _connectingProfileId = null;
    } else if (s == VPNStage.error || s == VPNStage.auth_failed) {
      _connectingProfileId = null;
      _refreshLastError();
    } else if (s == VPNStage.disconnected) {
      activeProfileId = null;
      _connectingProfileId = null;
    }
    notifyListeners();
  }

  Future<void> _refreshLastError() async {
    try {
      final reason = await _engine?.lastError();
      if (reason != null && reason.trim().isNotEmpty) {
        error = reason.trim();
        notifyListeners();
      }
    } catch (_) {}
  }

  void _onStatus(VpnStatus s) {
    status = s;
    notifyListeners();
  }

  void _onLog(VpnLog log) {
    logs.add('[${log.level.name}] ${log.message}');
    if (logs.length > 400) logs.removeRange(0, logs.length - 400);
    notifyListeners();
  }

  Future<void> _loadProfiles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _lastProfileId = prefs.getString(_lastProfileKey);
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        profiles = decoded
            .whereType<Map>()
            .map((e) => OvpnProfile.fromJson(Map<String, dynamic>.from(e)))
            .where((p) => p.config.trim().isNotEmpty)
            .toList();
      }
      if (_lastProfileId != null &&
          profiles.any((p) => p.id == _lastProfileId)) {
        activeProfileId = _lastProfileId;
      }
    } catch (_) {
      profiles = [];
    }
  }

  Future<void> _saveProfiles() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode(profiles.map((p) => p.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> addProfile(OvpnProfile profile) async {
    profiles = [...profiles, profile];
    await _saveProfiles();
    notifyListeners();
  }

  Future<void> removeProfile(String id) async {
    if (activeProfileId == id) await disconnect();
    profiles = profiles.where((p) => p.id != id).toList();
    await _saveProfiles();
    notifyListeners();
  }

  Future<void> connectProfile(OvpnProfile profile) async {
    final engine = _engine;
    if (engine == null || !ready) {
      error = 'موتور OpenVPN آماده نیست.';
      notifyListeners();
      return;
    }
    error = null;
    _connectingProfileId = profile.id;
    activeProfileId = profile.id;
    _lastProfileId = profile.id;
    stage = VPNStage.connecting;
    notifyListeners();
    unawaited(_saveLastProfile(profile.id));
    try {
      final started = await engine.connect(
        profile.config,
        profile.name,
        username: profile.username.trim().isEmpty
            ? null
            : profile.username.trim(),
        password: profile.password.isEmpty ? null : profile.password,
        privateKeyPassword: profile.privateKeyPassword.isEmpty
            ? null
            : profile.privateKeyPassword,
      );
      if (!started) {
        error = 'دسترسی VPN داده نشد.';
        _connectingProfileId = null;
        stage = VPNStage.denied;
        notifyListeners();
      }
    } on PlatformException catch (e) {
      error = [e.code, e.message].whereType<String>().join(': ');
      _connectingProfileId = null;
      stage = VPNStage.error;
      notifyListeners();
    } catch (e) {
      error = e.toString();
      _connectingProfileId = null;
      stage = VPNStage.error;
      notifyListeners();
    }
  }

  Future<void> _saveLastProfile(String id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastProfileKey, id);
    } catch (_) {}
  }

  Future<void> disconnect() async {
    if (_engine != null && isActive) {
      stage = VPNStage.disconnecting;
      _connectingProfileId = null;
      notifyListeners();
    }
    try {
      await _engine?.disconnect();
    } catch (_) {}
    activeProfileId = null;
    _connectingProfileId = null;
    notifyListeners();
  }

  Future<void> refreshLogs() async {
    try {
      final fetched = await _engine?.getLogs();
      if (fetched != null && fetched.isNotEmpty) {
        logs
          ..clear()
          ..addAll(fetched.map((l) => '[${l.level.name}] ${l.message}'));
        if (logs.length > 400) {
          logs.removeRange(0, logs.length - 400);
        }
        notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _stageSub?.cancel();
    _statusSub?.cancel();
    _logSub?.cancel();
    _engine?.dispose();
    super.dispose();
  }
}
