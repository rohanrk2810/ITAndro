import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Shown while the app checks for a saved sign-in. Same orange as the Android launch screen, so there is no flash.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.primary,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 112,
            height: 112,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(28)),
            child: Image.asset('assets/logo-icon.png'),
          ),
          const SizedBox(height: 20),
          const Text('SarasVidya', style: TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w500)),
          const SizedBox(height: 32),
          const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)),
        ]),
      ),
    );
  }
}
