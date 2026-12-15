import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../widgets/neu.dart';

/// Shown while the app checks for a saved sign-in: the plain ground with the logo raised on it, as the Android
/// launch screen draws it, so there is no flash and no wall of orange.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          NeuBox(
            radius: 32,
            distance: 10,
            padding: const EdgeInsets.all(20),
            child: SizedBox(width: 80, height: 80, child: Image.asset('assets/logo-icon.png')),
          ),
          const SizedBox(height: 24),
          Text('Sprint IT Academy', style: TextStyle(color: AppColors.onSurface, fontSize: 26, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Learn. Practise. Get placed.', style: TextStyle(color: AppColors.onSurfaceVariant, fontSize: 13)),
          const SizedBox(height: 36),
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary)),
        ]),
      ),
    );
  }
}
