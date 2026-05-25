import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../core/api_client.dart';
import '../core/env.dart';
import 'models.dart';

const _refreshKey = 'itilms.refreshToken';

/// The last signed-in account, so the app still opens (downloads, lock) when the phone is offline.
const _userKey = 'itilms.user';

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

  /// Signed in, though offline there may be no access token yet: the first call online fetches one.
  bool get signedIn => user != null;

  /// True when the app opened from the saved account because the server could not be reached.
  bool offline = false;

  Future<void> _apply(AuthResponse auth, [Map<String, dynamic>? userJson]) async {
    _accessToken = auth.accessToken;
    user = auth.user;
    offline = false;
    await _storage.write(key: _refreshKey, value: auth.refreshToken);
    if (userJson != null) await _storage.write(key: _userKey, value: jsonEncode(userJson));
    notifyListeners();
  }

  Future<void> _clear() async {
    _accessToken = null;
    user = null;
    offline = false;
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _userKey);
    notifyListeners();
  }

  /// Called once at launch: a stored refresh token signs the person back in silently.
  Future<void> bootstrap() async {
    try {
      final token = await refreshAccessToken();
      if (token == null && user == null && await _storage.read(key: _refreshKey) != null) {
        // The session is still saved but the server was out of reach: open with the saved account.
        final saved = await _storage.read(key: _userKey);
        if (saved != null) {
          user = AppUser.fromJson(jsonDecode(saved) as Map<String, dynamic>);
          offline = true;
        }
      }
    } catch (_) {
      // Anything unreadable just means signing in again.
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
      final data = res.data as Map<String, dynamic>;
      final auth = AuthResponse.fromJson(data);
      await _apply(auth, data['user'] as Map<String, dynamic>?);
      return auth.accessToken;
    } catch (e) {
      // Only a refused token ends the session; no network or a server hiccup keeps it for the next try.
      final status = e is DioException ? e.response?.statusCode : null;
      if (e is! DioException || status == 400 || status == 401 || status == 403) await _clear();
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
    await _apply(AuthResponse.fromJson(data), data['user'] as Map<String, dynamic>?);
    return null;
  }

  Future<void> verifyLoginCode(String challenge, String code) async {
    final res = await api.dio.post('/api/auth/verify-otp', data: {'challenge': challenge, 'code': code});
    final data = res.data as Map<String, dynamic>;
    await _apply(AuthResponse.fromJson(data), data['user'] as Map<String, dynamic>?);
  }

  /// Re-reads the signed-in account, e.g. after the forced password change clears mustChangePassword.
  Future<void> reloadUser() async {
    final res = await api.dio.get('/api/auth/me');
    user = AppUser.fromJson(res.data as Map<String, dynamic>);
    await _storage.write(key: _userKey, value: jsonEncode(res.data));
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
