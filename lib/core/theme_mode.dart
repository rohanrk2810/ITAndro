import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Light, dark, or whatever the phone is set to. Kept on this phone across launches.
enum AppThemeMode { system, light, dark }

class ThemeController extends ChangeNotifier {
  static const _key = 'theme_mode';
  final _storage = const FlutterSecureStorage();

  AppThemeMode mode = AppThemeMode.system;
  bool loaded = false;

  Future<void> load() async {
    try {
      final saved = await _storage.read(key: _key);
      mode = AppThemeMode.values.firstWhere((m) => m.name == saved, orElse: () => AppThemeMode.system);
    } catch (_) {
      // Unreadable: follow the phone.
    } finally {
      loaded = true;
      notifyListeners();
    }
  }

  Future<void> set(AppThemeMode next) async {
    if (next == mode) return;
    mode = next;
    notifyListeners();
    await _storage.write(key: _key, value: next.name);
  }

  /// Whether to draw dark, given the phone's own setting.
  bool isDark(bool phoneIsDark) => switch (mode) {
        AppThemeMode.system => phoneIsDark,
        AppThemeMode.light => false,
        AppThemeMode.dark => true,
      };
}
