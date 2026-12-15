import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Fingerprint (or the phone's own PIN) before the app opens. The session itself is unchanged:
/// this only keeps someone holding the unlocked phone out of a signed-in app.
class AppLock extends ChangeNotifier {
  static const _key = 'app_lock';

  /// Away longer than this and the app asks again on return.
  static const relockAfter = Duration(minutes: 2);

  final _storage = const FlutterSecureStorage();
  final _auth = LocalAuthentication();

  bool loaded = false;
  bool enabled = false;
  bool unlocked = false;
  DateTime? _leftAt;

  Future<void> load() async {
    try {
      enabled = await _storage.read(key: _key) == 'on';
    } catch (_) {
      // Unreadable storage: open without the lock rather than leave the app stuck on the splash.
      enabled = false;
    } finally {
      loaded = true;
      notifyListeners();
    }
  }

  /// Whether the phone has a fingerprint, face or screen lock the app can ask for.
  late final Future<bool> availability = available();

  Future<bool> available() async {
    try {
      return await _auth.isDeviceSupported();
    } on PlatformException {
      return false;
    }
  }

  /// Shows the system prompt. Falls back to the phone's PIN or pattern when the fingerprint does not work.
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(stickyAuth: true, biometricOnly: false),
      );
    } on PlatformException {
      return false;
    }
  }

  Future<bool> unlock() async {
    final ok = await authenticate('Unlock Sprint IT Academy');
    if (ok) {
      unlocked = true;
      notifyListeners();
    }
    return ok;
  }

  /// Turning it on asks for the fingerprint first, so nobody locks themselves out by mistake.
  Future<bool> setEnabled(bool on) async {
    if (on && !await authenticate('Confirm to turn on fingerprint unlock')) return false;
    enabled = on;
    unlocked = true;
    await (on ? _storage.write(key: _key, value: 'on') : _storage.delete(key: _key));
    notifyListeners();
    return true;
  }

  void wentToBackground() => _leftAt = DateTime.now();

  void cameBack() {
    final left = _leftAt;
    _leftAt = null;
    if (enabled && unlocked && left != null && DateTime.now().difference(left) > relockAfter) {
      unlocked = false;
      notifyListeners();
    }
  }

  /// Signing out ends the lock too: the next person to sign in on this phone chooses for themselves.
  Future<void> clear() async {
    enabled = false;
    unlocked = false;
    await _storage.delete(key: _key);
    notifyListeners();
  }
}
