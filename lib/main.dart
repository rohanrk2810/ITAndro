import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auth/auth_service.dart';
import 'core/theme.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'screens/password_screens.dart';
import 'screens/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final auth = AuthService()..bootstrap();
  runApp(ChangeNotifierProvider.value(value: auth, child: const ItIlmsApp()));
}

class ItIlmsApp extends StatefulWidget {
  const ItIlmsApp({super.key});

  @override
  State<ItIlmsApp> createState() => _ItIlmsAppState();
}

class _ItIlmsAppState extends State<ItIlmsApp> {
  /// The splash stays at least this long, so a fast sign-in check does not flicker past it.
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _splashDone = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    return MaterialApp(
      title: 'SarasVidya',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: !auth.ready || !_splashDone
          ? const SplashScreen()
          : !auth.signedIn
              ? const LoginScreen()
              : auth.user!.mustChangePassword
                  ? const ChangePasswordScreen(forced: true)
                  : const HomeScreen(),
    );
  }
}
