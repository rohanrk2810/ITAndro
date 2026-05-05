import 'package:flutter/material.dart';

/// The design canvas's colours (Material 3, light). Change them here, never in a screen.
abstract final class AppColors {
  static const primary = Color(0xFFC2410C);
  static const primaryContainer = Color(0xFFFFDBCC);
  static const onPrimaryContainer = Color(0xFF3A0F00);
  static const tertiary = Color(0xFF00658E);
  static const tertiaryContainer = Color(0xFFC7E7FF);
  static const onTertiaryContainer = Color(0xFF001E2E);
  static const surface = Color(0xFFFFF8F6);
  static const surfaceContainer = Color(0xFFF6EBE6);
  static const onSurface = Color(0xFF231917);
  static const onSurfaceVariant = Color(0xFF53433E);
  static const outline = Color(0xFF85736C);
  static const outlineVariant = Color(0xFFD8C2BA);
  static const error = Color(0xFFBA1A1A);
  static const progressTrack = Color(0xFFF6DED4);
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.primary).copyWith(
    primary: AppColors.primary,
    onPrimary: Colors.white,
    primaryContainer: AppColors.primaryContainer,
    onPrimaryContainer: AppColors.onPrimaryContainer,
    tertiary: AppColors.tertiary,
    onTertiary: Colors.white,
    tertiaryContainer: AppColors.tertiaryContainer,
    onTertiaryContainer: AppColors.onTertiaryContainer,
    surface: AppColors.surface,
    surfaceContainer: AppColors.surfaceContainer,
    onSurface: AppColors.onSurface,
    onSurfaceVariant: AppColors.onSurfaceVariant,
    outline: AppColors.outline,
    outlineVariant: AppColors.outlineVariant,
    error: AppColors.error,
  );
  final base = ThemeData(colorScheme: scheme, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: AppColors.surface,
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
    cardTheme: CardTheme(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppColors.outlineVariant),
      ),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48))),
    progressIndicatorTheme: const ProgressIndicatorThemeData(linearTrackColor: AppColors.progressTrack),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: AppColors.surfaceContainer,
      indicatorColor: AppColors.primaryContainer,
      surfaceTintColor: Colors.transparent,
    ),
    tabBarTheme: const TabBarTheme(dividerColor: AppColors.outlineVariant),
  );
}
