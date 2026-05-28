import 'package:flutter/material.dart';

/// One set of the app's colours.
class Palette {
  const Palette({
    required this.primary,
    required this.primaryText,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.tertiary,
    required this.tertiaryContainer,
    required this.onTertiaryContainer,
    required this.surface,
    required this.surfaceContainer,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.outline,
    required this.outlineVariant,
    required this.error,
    required this.success,
    required this.progressTrack,
    required this.shadowDark,
    required this.shadowLight,
  });

  final Color primary, primaryText, primaryContainer, onPrimaryContainer;
  final Color tertiary, tertiaryContainer, onTertiaryContainer;
  final Color surface, surfaceContainer, onSurface, onSurfaceVariant, outline, outlineVariant;
  final Color error, success, progressTrack, shadowDark, shadowLight;

  /// The design canvas: soft neumorphism on a cool grey ground, brand orange for the main action.
  static const light = Palette(
    primary: Color(0xFFC2410C),
    primaryText: Color(0xFFA8380A),
    primaryContainer: Color(0xFFFFDBCC),
    onPrimaryContainer: Color(0xFF3A0F00),
    tertiary: Color(0xFF00658E),
    tertiaryContainer: Color(0xFFC7E7FF),
    onTertiaryContainer: Color(0xFF001E2E),
    surface: Color(0xFFE6EAF0),
    surfaceContainer: Color(0xFFDDE2EA),
    onSurface: Color(0xFF2D3340),
    onSurfaceVariant: Color(0xFF535B69),
    outline: Color(0xFF8A92A0),
    outlineVariant: Color(0xFFC9CFD8),
    error: Color(0xFFBA1A1A),
    success: Color(0xFF2E7D32),
    progressTrack: Color(0xFFD3D8E0),
    shadowDark: Color(0xFFC3C9D3),
    shadowLight: Color(0xFFFFFFFF),
  );

  /// The same neumorphism at night: a slate ground, shadows a shade darker and lighter, a brighter orange.
  static const dark = Palette(
    primary: Color(0xFFEA580C),
    primaryText: Color(0xFFFDBA74),
    primaryContainer: Color(0xFF5A2410),
    onPrimaryContainer: Color(0xFFFFDBCC),
    tertiary: Color(0xFF7DD3FC),
    tertiaryContainer: Color(0xFF0B3A52),
    onTertiaryContainer: Color(0xFFC7E7FF),
    surface: Color(0xFF292D34),
    surfaceContainer: Color(0xFF23272D),
    onSurface: Color(0xFFE6E9EE),
    onSurfaceVariant: Color(0xFFA9B1BD),
    outline: Color(0xFF79818E),
    outlineVariant: Color(0xFF3D434C),
    error: Color(0xFFFF8A80),
    success: Color(0xFF81C784),
    progressTrack: Color(0xFF1F2328),
    shadowDark: Color(0xFF1C1F24),
    shadowLight: Color(0xFF363B44),
  );
}

/// The colours in use, light or dark. Screens read them here and never write a colour of their own.
/// The app is rebuilt from the top when the theme changes, so every screen picks up the new set.
abstract final class AppColors {
  static Palette current = Palette.light;
  static bool get isDark => identical(current, Palette.dark);

  static Color get primary => current.primary;

  /// Orange for text and icons on the ground: [primary] itself is a shade too weak there for small text.
  static Color get primaryText => current.primaryText;
  static Color get primaryContainer => current.primaryContainer;
  static Color get onPrimaryContainer => current.onPrimaryContainer;
  static Color get tertiary => current.tertiary;
  static Color get tertiaryContainer => current.tertiaryContainer;
  static Color get onTertiaryContainer => current.onTertiaryContainer;
  static Color get surface => current.surface;
  static Color get surfaceContainer => current.surfaceContainer;
  static Color get onSurface => current.onSurface;
  static Color get onSurfaceVariant => current.onSurfaceVariant;
  static Color get outline => current.outline;
  static Color get outlineVariant => current.outlineVariant;
  static Color get error => current.error;

  /// Green for passed, present, paid.
  static Color get success => current.success;
  static Color get progressTrack => current.progressTrack;

  /// The two lights of neumorphism: a shadow below-right and a highlight above-left.
  static Color get shadowDark => current.shadowDark;
  static Color get shadowLight => current.shadowLight;
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.primary, brightness: AppColors.isDark ? Brightness.dark : Brightness.light).copyWith(
    primary: AppColors.primary,
    onPrimary: Colors.white,
    brightness: AppColors.isDark ? Brightness.dark : Brightness.light,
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
    appBarTheme: AppBarTheme(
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
        side: BorderSide(color: AppColors.outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.primaryText)),
    progressIndicatorTheme: ProgressIndicatorThemeData(linearTrackColor: AppColors.progressTrack),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surfaceContainer,
      indicatorColor: AppColors.primaryContainer,
      surfaceTintColor: Colors.transparent,
    ),
    tabBarTheme: TabBarTheme(dividerColor: AppColors.outlineVariant),
  );
}
