import 'package:flutter/foundation.dart';

import 'services/free_configs_service.dart';
import 'services/openvpn_controller.dart';
import 'services/update_service.dart';

/// Shared UI/app state: current tab, revision counter for server changes,
/// the OpenVPN controller, the free-configs sync service and the updater.
class AppState extends ChangeNotifier {
  AppState() {
    openvpn = OpenVpnController();
    freeConfigs = FreeConfigsService(
      openvpn: openvpn,
      onServersChanged: serversChanged,
    );
    updates = UpdateService();
  }

  late final OpenVpnController openvpn;
  late final FreeConfigsService freeConfigs;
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
