import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'auth/auth_service.dart';
import 'core/app_lock.dart';
import 'core/app_update.dart';
import 'core/offline_videos.dart';
import 'core/theme.dart';
import 'core/theme_mode.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/login_screen.dart';
import 'screens/password_screens.dart';
import 'screens/splash_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final auth = AuthService()..bootstrap();
  final lock = AppLock()..load();
  final themes = ThemeController()..load();
  final videos = OfflineVideos(auth.api.dio)..load();
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider.value(value: lock),
      ChangeNotifierProvider.value(value: themes),
      ChangeNotifierProvider.value(value: videos),
    ],
    child: const ItIlmsApp(),
  ));
}

class ItIlmsApp extends StatefulWidget {
  const ItIlmsApp({super.key});

  @override
  State<ItIlmsApp> createState() => _ItIlmsAppState();
}

class _ItIlmsAppState extends State<ItIlmsApp> with WidgetsBindingObserver {
  /// The splash stays at least this long, so a fast sign-in check does not flicker past it.
  bool _splashDone = false;
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final _update = AppUpdate(_navigatorKey);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _splashDone = true);
      _update.check();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Away a while (see [AppLock.relockAfter]) and the fingerprint is asked for again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = context.read<AppLock>();
    if (state == AppLifecycleState.paused) lock.wentToBackground();
    if (state == AppLifecycleState.resumed) {
      lock.cameBack();
      _update.check();
    }
  }

  /// The phone switched between light and dark: follow it when the app is set to do so.
  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthService>();
    final lock = context.watch<AppLock>();
    final themes = context.watch<ThemeController>();
    final phoneDark = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    final dark = themes.isDark(phoneDark);
    // Screens read AppColors while building; a new key rebuilds all of them with the new set.
    AppColors.current = dark ? Palette.dark : Palette.light;
    return MaterialApp(
      key: ValueKey(dark),
      navigatorKey: _navigatorKey,
      title: 'Sprint IT Academy',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      // The lock lies over the app rather than replacing it, so whatever was open (a payment, a lesson) is kept.
      builder: (context, child) => Stack(children: [
        if (child != null) child,
        if (auth.signedIn && lock.enabled && !lock.unlocked && _splashDone) const LockScreen(),
      ]),
      home: !auth.ready || !lock.loaded || !themes.loaded || !_splashDone
          ? const SplashScreen()
          : !auth.signedIn
              ? const LoginScreen()
              : auth.user!.mustChangePassword
                  ? const ChangePasswordScreen(forced: true)
                  : const HomeScreen(),
    );
  }
}
