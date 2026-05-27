import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/class_monitor.dart';
import '../core/theme.dart';
import '../widgets/neu.dart';
import 'live_room_screen.dart';

/// Before a monitored class, as on the website: what is checked and why, and no way in without the camera
/// (and the microphone when the institute requires it).
class MonitorGateScreen extends StatefulWidget {
  const MonitorGateScreen({super.key, required this.join, required this.settings});

  final Map<String, dynamic> join;
  final Map<String, dynamic> settings;

  @override
  State<MonitorGateScreen> createState() => _MonitorGateScreenState();
}

class _MonitorGateScreenState extends State<MonitorGateScreen> {
  bool _asking = false;
  String? _problem;

  Future<void> _allow() async {
    final navigator = Navigator.of(context);
    final monitor = ClassMonitor(
      api: context.read<AuthService>().api.dio,
      classSessionId: (widget.join['classSessionId'] as num).toInt(),
      settings: widget.settings,
    );
    setState(() {
      _asking = true;
      _problem = null;
    });
    try {
      await monitor.start();
    } on MonitorProblem catch (e) {
      monitor.dispose();
      if (mounted) {
        setState(() {
          _asking = false;
          _problem = e.message;
        });
      }
      return;
    }
    if (!mounted) {
      monitor.dispose();
      return;
    }
    await navigator.pushReplacement(MaterialPageRoute(builder: (_) => LiveRoomScreen(join: widget.join, monitor: monitor)));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.settings;
    final mic = s['microphoneRequired'] == true;
    final points = [
      'Your camera is used only to check that your face is visible.',
      'No pictures or video are stored. Only short notes are kept, such as "face not visible for 20 seconds".',
      'Your trainer and the administrator can see those notes.',
      if (s['tabSwitchCheck'] == true) 'Leaving the app during the class is noted.',
      if (s['attendancePenalty'] == true) 'Time with your face missing or away from the app is not counted in your attendance.',
      if (s['autoRemove'] == true) 'Repeated serious notes remove you from the class; you may rejoin.',
      if (mic) 'Your microphone is also needed. Nothing is listened to or recorded; a note is kept only if it is turned off.',
      'Your own camera stays with the check, so it is not shown to the class from the phone.',
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Monitored class')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          NeuBox(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Icons.verified_user_outlined, color: AppColors.primaryText),
                SizedBox(width: 10),
                Expanded(child: Text('Camera monitoring is on for this class', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
              ]),
              const SizedBox(height: 6),
              const Text('Your institute has turned on attendance monitoring for this class.',
                  style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
              const SizedBox(height: 14),
              for (final p in points)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(padding: EdgeInsets.only(top: 7, right: 10), child: Icon(Icons.circle, size: 6, color: AppColors.onSurfaceVariant)),
                    Expanded(child: Text(p, style: const TextStyle(fontSize: 14, height: 1.35))),
                  ]),
                ),
              const SizedBox(height: 6),
              const Text('Sit in good light with your face in view of the front camera.', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            ]),
          ),
          if (_problem != null) ...[
            const SizedBox(height: 16),
            Text(_problem!, style: const TextStyle(color: AppColors.error)),
          ],
          const SizedBox(height: 22),
          NeuButton(
            primary: true,
            icon: Icons.videocam_outlined,
            label: mic ? 'Allow camera and microphone, and join' : 'Allow camera and join',
            busy: _asking,
            onPressed: _asking ? null : _allow,
          ),
        ],
      ),
    );
  }
}
