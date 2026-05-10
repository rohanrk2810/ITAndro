import 'package:flutter/material.dart';

/// The design canvas's colours: soft neumorphism on a cool grey ground, brand orange for the main action.
/// Change them here, never in a screen.
abstract final class AppColors {
  static const primary = Color(0xFFC2410C);

  /// Orange for text and icons on the grey ground: [primary] itself is a shade too light there for small text.
  static const primaryText = Color(0xFFA8380A);
  static const primaryContainer = Color(0xFFFFDBCC);
  static const onPrimaryContainer = Color(0xFF3A0F00);
  static const tertiary = Color(0xFF00658E);
  static const tertiaryContainer = Color(0xFFC7E7FF);
  static const onTertiaryContainer = Color(0xFF001E2E);
  static const surface = Color(0xFFE6EAF0);
  static const surfaceContainer = Color(0xFFDDE2EA);
  static const onSurface = Color(0xFF2D3340);
  static const onSurfaceVariant = Color(0xFF535B69);
  static const outline = Color(0xFF8A92A0);
  static const outlineVariant = Color(0xFFC9CFD8);
  static const error = Color(0xFFBA1A1A);
  static const progressTrack = Color(0xFFD3D8E0);

  /// The two lights of neumorphism: dark below-right, white above-left.
  static const shadowDark = Color(0xFFC3C9D3);
  static const shadowLight = Color(0xFFFFFFFF);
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
      scrolledUnderElevation: 0,
    ),
    // Screens not yet on NeuBox still use Card: flat on the ground, rounded, no border.
    cardTheme: CardTheme(
      color: AppColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 48), textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        foregroundColor: AppColors.primaryText,
        side: const BorderSide(color: AppColors.outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.primaryText)),
    progressIndicatorTheme: const ProgressIndicatorThemeData(linearTrackColor: AppColors.progressTrack),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: AppColors.surfaceContainer,
      indicatorColor: AppColors.primaryContainer,
      surfaceTintColor: Colors.transparent,
    ),
    tabBarTheme: const TabBarTheme(dividerColor: AppColors.outlineVariant),
  );
}
