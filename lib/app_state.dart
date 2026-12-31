import 'package:flutter/foundation.dart';

import 'services/embedded_cores_service.dart';
import 'services/engine_options_service.dart';
import 'services/free_configs_service.dart';
import 'services/openvpn_controller.dart';
import 'services/radar/radar_controller.dart';
import 'services/update_service.dart';

/// Shared UI/app state: current tab, revision counter for server changes,
/// the OpenVPN controller, the free-configs sync service, the embedded
/// WARP/Psiphon/Tor cores and the updater.
class AppState extends ChangeNotifier {
  AppState() {
    openvpn = OpenVpnController();
    freeConfigs = FreeConfigsService(
      openvpn: openvpn,
      onServersChanged: serversChanged,
    );
    engineOptions = EngineOptionsService();
    embedded = EmbeddedCoresService(
      openvpn: openvpn,
      freeConfigs: freeConfigs,
      onServersChanged: serversChanged,
      engineOptions: engineOptions,
    );
    radar = RadarController(
      openvpn: openvpn,
      embedded: embedded,
      freeConfigs: freeConfigs,
    );
    // Daily sync / probing must not run while an embedded core is starting or
    // connected, or while the Internet Radar is measuring the line, otherwise
    // the probe core competes with the tunnel / skews the radar's numbers.
    freeConfigs.isBusy = () => embedded.isActive || radar.running || radar.restoring;
    updates = UpdateService();
  }

  late final OpenVpnController openvpn;
  late final FreeConfigsService freeConfigs;
  late final EngineOptionsService engineOptions;
  late final EmbeddedCoresService embedded;
  late final RadarController radar;
  late final UpdateService updates;

  int _tab = 0;
  int _serversRevision = 0;

  int get tab => _tab;
  int get serversRevision => _serversRevision;

  void goTab(int index) {
    if (index == _tab) return;
    _tab = index;
    notifyListeners();
  }

  /// Call after servers/subscriptions/active server changed so other tabs can
  /// refresh.
  void serversChanged() {
    _serversRevision++;
    notifyListeners();
  }
}
