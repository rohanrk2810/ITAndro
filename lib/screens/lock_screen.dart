import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/app_lock.dart';
import '../core/theme.dart';
import '../widgets/neu.dart';

/// Shown over a signed-in app when fingerprint unlock is on. Asks at once; the button asks again.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  Future<void> _ask() async {
    if (_asking) return;
    setState(() => _asking = true);
    await context.read<AppLock>().unlock();
    if (mounted) setState(() => _asking = false);
  }

  Future<void> _signOut() async {
    final auth = context.read<AuthService>();
    final lock = context.read<AppLock>();
    await lock.clear();
    await auth.logout();
  }

  @override
  Widget build(BuildContext context) {
    final name = context.read<AuthService>().user?.fullName ?? '';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(children: [
            const Spacer(),
            NeuBox(
              radius: 40,
              padding: const EdgeInsets.all(22),
              child: Icon(Icons.fingerprint, size: 56, color: AppColors.primaryText),
            ),
            const SizedBox(height: 24),
            const Text('Sprint IT Academy is locked', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(name, style: TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              child: NeuButton(primary: true, icon: Icons.fingerprint, label: 'Unlock', busy: _asking, onPressed: _asking ? null : _ask),
            ),
            const Spacer(),
            TextButton(onPressed: _signOut, child: const Text('Sign out and use the password')),
          ]),
        ),
      ),
    );
  }
}
