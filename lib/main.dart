import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sing_box/sing_box.dart';

import 'app_state.dart';
import 'screens/root_shell.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.bgSoft,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  String? initError;
  try {
    await SingBox.instance.initialize(
      const SingBoxOptions(
        logMaxLines: 2000,
        android: SingBoxAndroidOptions(
          notificationTitle: 'SV VPN',
          notificationContent: 'اتصال امن برقرار است',
          notificationIcon: 'ic_vpn',
          showTrafficInNotification: true,
          showStopAction: true,
          stopActionTitle: 'قطع اتصال',
          sessionName: 'SV VPN',
        ),
      ),
    );
  } catch (e) {
    initError = e.toString();
  }

  final app = AppState();
  await app.openvpn.init();
  if (initError == null) {
    await app.engineOptions.init();
    await app.embedded.init();
    await app.freeConfigs.init();
    await app.updates.init();
    await app.radar.init();
    // Daily refresh of public Telegram configs; it skips itself while a VPN
    // is active and retries when the tunnel disconnects.
    unawaited(app.freeConfigs.syncIfDue());
    // Check GitHub Releases for a newer version (silent, throttled).
    unawaited(app.updates.checkForUpdate());
  }

  runApp(TakVpnApp(app: app, initError: initError));
}

class TakVpnApp extends StatelessWidget {
  const TakVpnApp({super.key, required this.app, this.initError});

  final AppState app;
  final String? initError;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SV VPN',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      locale: const Locale('fa', 'IR'),
      supportedLocales: const [Locale('fa', 'IR'), Locale('en', 'US')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: initError == null
          ? RootShell(app: app)
          : _InitErrorScreen(message: initError!),
    );
  }
}

class _InitErrorScreen extends StatelessWidget {
  const _InitErrorScreen({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 56),
                const SizedBox(height: 16),
                Text(
                  'راه‌اندازی هسته VPN ناموفق بود',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 10),
                SelectableText(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
