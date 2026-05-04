import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/api_client.dart';
import '../core/env.dart';
import 'models.dart';

const _refreshKey = 'itilms.refreshToken';

/// A sign-in that still needs the code emailed to [email].
class LoginChallenge {
  const LoginChallenge(this.challenge, this.email);
  final String challenge;
  final String email;
}

class AuthService extends ChangeNotifier {
  AuthService() {
    api = ApiClient(readAccessToken: () => _accessToken, refresh: refreshAccessToken);
  }

  late final ApiClient api;
  final _storage = const FlutterSecureStorage();

  String? _accessToken;
  AppUser? user;
  bool ready = false;

  /// Plain client for the refresh call itself, so it never loops through the 401 handler.
  final _bare = Dio(BaseOptions(baseUrl: apiBaseUrl, connectTimeout: const Duration(seconds: 15)));

  /// One in-flight refresh shared by every caller: refresh tokens rotate, and reusing one revokes the session.
  Future<String?>? _refreshing;

  bool get signedIn => user != null && _accessToken != null;

  Future<void> _apply(AuthResponse auth) async {
    _accessToken = auth.accessToken;
    user = auth.user;
    await _storage.write(key: _refreshKey, value: auth.refreshToken);
    notifyListeners();
  }

  Future<void> _clear() async {
    _accessToken = null;
    user = null;
    await _storage.delete(key: _refreshKey);
    notifyListeners();
  }

  /// Called once at launch: a stored refresh token signs the person back in silently.
  Future<void> bootstrap() async {
    try {
      await refreshAccessToken();
    } finally {
      ready = true;
      notifyListeners();
    }
  }

  Future<String?> refreshAccessToken() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  /// While a website page is open it owns the rotating refresh token; the app must not spend it meanwhile.
  int webHolds = 0;

  Future<String?> readRefreshToken() => _storage.read(key: _refreshKey);

  /// The website rotated the refresh token: keep the newest one so the next app launch still signs in.
  Future<void> rememberRefreshToken(String token) => _storage.write(key: _refreshKey, value: token);

  Future<String?> _doRefresh() async {
    if (webHolds > 0) return null;
    final stored = await _storage.read(key: _refreshKey);
    if (stored == null) return null;
    try {
      final res = await _bare.post('/api/auth/refresh', data: {'refreshToken': stored});
      final auth = AuthResponse.fromJson(res.data as Map<String, dynamic>);
      await _apply(auth);
      return auth.accessToken;
    } catch (_) {
      await _clear();
      return null;
    }
  }

  /// Signs in, or returns what is still owed: everyone but a student must also enter an emailed code.
  Future<LoginChallenge?> login(String identifier, String password, {String? captchaToken}) async {
    final res = await api.dio.post('/api/auth/login', data: {
      'identifier': identifier,
      'password': password,
      if (captchaToken != null) 'captchaToken': captchaToken,
    });
    final data = res.data as Map<String, dynamic>;
    if (data['otpRequired'] == true) {
      return LoginChallenge(data['otpChallenge'] as String, data['otpEmail'] as String? ?? 'your email');
    }
    await _apply(AuthResponse.fromJson(data));
    return null;
  }

  Future<void> verifyLoginCode(String challenge, String code) async {
    final res = await api.dio.post('/api/auth/verify-otp', data: {'challenge': challenge, 'code': code});
    await _apply(AuthResponse.fromJson(res.data as Map<String, dynamic>));
  }

  /// Re-reads the signed-in account, e.g. after the forced password change clears mustChangePassword.
  Future<void> reloadUser() async {
    final res = await api.dio.get('/api/auth/me');
    user = AppUser.fromJson(res.data as Map<String, dynamic>);
    notifyListeners();
  }

  Future<void> changePassword(String current, String next) async {
    await api.dio.post('/api/auth/change-password', data: {'currentPassword': current, 'newPassword': next});
    await reloadUser();
  }

  /// Sends a one-time code to the email; no session needed.
  Future<void> forgotPassword(String email, {String? captchaToken}) =>
      _bare.post('/api/auth/forgot-password', data: {'email': email, if (captchaToken != null) 'captchaToken': captchaToken});

  Future<void> resetPassword(String email, String otp, String newPassword) =>
      _bare.post('/api/auth/reset-password', data: {'email': email, 'otp': otp, 'newPassword': newPassword});

  Future<void> logout() async {
    final stored = await _storage.read(key: _refreshKey);
    await _clear();
    if (stored != null) {
      // Best effort: the session is already gone on this device either way.
      await _bare.post('/api/auth/logout', data: {'refreshToken': stored}).then((_) {}, onError: (_) {});
    }
  }
}
