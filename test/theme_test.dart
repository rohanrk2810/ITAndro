import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/core/theme.dart';
import 'package:itilms_mobile/core/theme_mode.dart';

void main() {
  test('the theme follows the phone only when set to', () {
    final t = ThemeController();
    expect(t.isDark(true), isTrue);
    expect(t.isDark(false), isFalse);
    t.mode = AppThemeMode.light;
    expect(t.isDark(true), isFalse);
    t.mode = AppThemeMode.dark;
    expect(t.isDark(false), isTrue);
  });

  test('screens read the palette in use', () {
    AppColors.current = Palette.dark;
    expect(AppColors.isDark, isTrue);
    expect(AppColors.surface, Palette.dark.surface);
    AppColors.current = Palette.light;
    expect(AppColors.surface, Palette.light.surface);
  });
}
