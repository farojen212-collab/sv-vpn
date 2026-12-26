import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import 'home_tab.dart';
import 'logs_tab.dart';
import 'openvpn_tab.dart';
import 'servers_tab.dart';
import 'services_tab.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key, required this.app});

  final AppState app;

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  AppState get _app => widget.app;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _app,
      builder: (context, _) {
        final tab = _app.tab;
        return PopScope(
          canPop: tab == 0,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && tab != 0) _app.goTab(0);
          },
          child: Scaffold(
            backgroundColor: AppColors.bg,
            body: IndexedStack(
              index: tab,
              children: [
                HomeTab(app: _app),
                ServersTab(app: _app),
                OpenVpnTab(app: _app),
                ServicesTab(app: _app),
                LogsTab(app: _app),
              ],
            ),
            bottomNavigationBar: DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: NavigationBar(
                selectedIndex: tab,
                onDestinationSelected: _app.goTab,
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.shield_outlined),
                    selectedIcon: Icon(Icons.shield_rounded),
                    label: 'اتصال',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.dns_outlined),
                    selectedIcon: Icon(Icons.dns_rounded),
                    label: 'سرورها',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.vpn_key_outlined),
                    selectedIcon: Icon(Icons.vpn_key_rounded),
                    label: 'OpenVPN',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.public_outlined),
                    selectedIcon: Icon(Icons.public_rounded),
                    label: 'سرویس‌ها',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.terminal_outlined),
                    selectedIcon: Icon(Icons.terminal_rounded),
                    label: 'گزارش‌ها',
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
