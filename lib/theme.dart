import 'package:flutter/material.dart';

/// Central palette for the app's Material 3 Google Dark look, following MLM
/// VPN's visual language (https://github.com/mlmvpn/mlmvpn_android, original
/// developer: mlmvpn): near-black background, layered dark surfaces, light-blue
/// primary and soft green/yellow/red status accents.
abstract final class AppColors {
  static const bg = Color(0xFF0F0F0F);
  static const bgSoft = Color(0xFF141317);
  static const surface = Color(0xFF1C1B1F);
  static const surfaceHigh = Color(0xFF2A2930);
  static const border = Color(0x12FFFFFF);
  static const borderStrong = Color(0x24FFFFFF);

  /// Rim/border and top sheen used by the cards.
  static const glassBorder = Color(0x14FFFFFF);
  static const glassTop = Color(0xFF212026);
  static const glassBottom = Color(0xFF1C1B1F);

  static const primary = Color(0xFF8AB4F8);
  static const onPrimary = Color(0xFF0B1D33);
  static const primaryBright = Color(0xFFAECBFA);
  static const cyan = Color(0xFF90CAF9);
  static const accent = Color(0xFFC58AF9);
  static const success = Color(0xFF81C995);
  static const danger = Color(0xFFCF6679);
  static const warning = Color(0xFFFDD663);
  static const muted = Color(0xFF938F99);
  static const mutedStrong = Color(0xFFCAC4D0);
  static const onSurface = Color(0xFFE6E1E5);
}

ThemeData buildAppTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: AppColors.primary,
        brightness: Brightness.dark,
      ).copyWith(
        primary: AppColors.primary,
        onPrimary: AppColors.onPrimary,
        secondary: AppColors.accent,
        onSecondary: const Color(0xFF1F0B2E),
        surface: AppColors.surface,
        onSurface: AppColors.onSurface,
        error: AppColors.danger,
        onError: const Color(0xFF2A0606),
        outline: AppColors.muted,
        surfaceContainerHighest: AppColors.surfaceHigh,
      );

  final textTheme = base.textTheme
      .apply(
        fontFamily: 'Vazirmatn',
        bodyColor: AppColors.onSurface,
        displayColor: AppColors.onSurface,
      )
      .copyWith(
        headlineMedium: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 24,
          fontWeight: FontWeight.w700,
          height: 1.3,
          color: AppColors.onSurface,
        ),
        titleLarge: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 19,
          fontWeight: FontWeight.w700,
          height: 1.3,
          color: AppColors.onSurface,
        ),
        titleMedium: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 15,
          fontWeight: FontWeight.w600,
          height: 1.4,
          color: AppColors.onSurface,
        ),
        bodyMedium: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 13.5,
          height: 1.6,
          color: AppColors.onSurface,
        ),
        bodySmall: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 12,
          height: 1.6,
          color: AppColors.muted,
        ),
        labelLarge: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      );

  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.bg,
    textTheme: textTheme,
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: AppColors.onSurface,
      ),
      iconTheme: IconThemeData(color: AppColors.onSurface),
    ),
    cardTheme: CardThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: const BorderSide(color: AppColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.border,
      thickness: 1,
      space: 1,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      hintStyle: const TextStyle(
        fontFamily: 'Vazirmatn',
        color: AppColors.muted,
        fontSize: 13,
      ),
      labelStyle: const TextStyle(
        fontFamily: 'Vazirmatn',
        color: AppColors.muted,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.4),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: AppColors.danger),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.onPrimary,
        disabledBackgroundColor: AppColors.surfaceHigh,
        disabledForegroundColor: AppColors.muted,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.onSurface,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        side: const BorderSide(color: AppColors.borderStrong),
        textStyle: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        textStyle: const TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: AppColors.onSurface),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surfaceHigh,
      contentTextStyle: const TextStyle(
        fontFamily: 'Vazirmatn',
        color: AppColors.onSurface,
        fontSize: 13,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: const TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 17,
        fontWeight: FontWeight.w700,
        color: AppColors.onSurface,
      ),
      contentTextStyle: const TextStyle(
        fontFamily: 'Vazirmatn',
        fontSize: 13.5,
        height: 1.7,
        color: AppColors.onSurface,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.onSurface,
      height: 68,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontFamily: 'Vazirmatn',
          fontSize: 11,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? AppColors.onSurface : AppColors.muted,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 24,
          color: selected ? AppColors.surface : AppColors.muted,
        );
      }),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.primary,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.onPrimary
            : AppColors.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.primary
            : AppColors.surfaceHigh,
      ),
    ),
  );
}
