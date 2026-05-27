import 'package:flutter/material.dart';
import 'package:flutter_background/flutter_background.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/class_monitor.dart';
import 'live_host_panel.dart';

/// In the class: everyone's video, plus mic and camera switches the server allowed for this person.
class LiveRoomScreen extends StatefulWidget {
  const LiveRoomScreen({super.key, required this.join, this.monitor});

  /// The join response: serverUrl, token, canMic, canCamera and the class details.
  final Map<String, dynamic> join;

  /// Set when monitoring is on for this student: started at the gate, stopped when the room closes.
  final ClassMonitor? monitor;

  @override
  State<LiveRoomScreen> createState() => _LiveRoomScreenState();
}

class _LiveRoomScreenState extends State<LiveRoomScreen> with WidgetsBindingObserver {
  final Room _room = Room();
  late final EventsListener<RoomEvent> _events = _room.createListener();
  String? _error;
  bool _connecting = true;
  bool _leaving = false;
  String? _ended;

  bool get _canMic => widget.join['canMic'] == true;
  /// Under monitoring the front camera belongs to the face check; Android lets only one user have it.
  bool get _canCamera => widget.join['canCamera'] == true && widget.monitor == null;
  rtc.RTCVideoRenderer? _monitorView;
  bool get _canShare => widget.join['canScreenShare'] == true;

  /// The class trainer or staff: they get the people panel and End class.
  bool get _host => widget.join['roomAdmin'] == true;
  int get _liveSessionId => (widget.join['liveSessionId'] as num).toInt();

  @override
  void initState() {
    super.initState();
    final monitor = widget.monitor;
    if (monitor != null) {
      WidgetsBinding.instance.addObserver(this);
      monitor.addListener(_onMonitor);
      final view = rtc.RTCVideoRenderer();
      view.initialize().then((_) {
        view.srcObject = monitor.camera;
        if (mounted) setState(() => _monitorView = view);
      });
    }
    _events
      ..listen((_) {
        if (mounted) setState(() {});
      })
      ..on<RoomDisconnectedEvent>((e) {
        // Leaving by the button pops the screen; anything else means the class ended or the line dropped.
        if (mounted && !_leaving) {
          setState(() => _ended = switch (e.reason) {
                DisconnectReason.roomDeleted => 'The class has ended.',
                DisconnectReason.participantRemoved => widget.monitor != null
                    ? 'You were removed from the class after repeated monitoring notes. You may join again.'
                    : 'You were removed from the class.',
                _ => 'You were disconnected from the class.',
              });
        }
      });
    _connect();
  }

  Future<void> _connect() async {
    try {
      await _room.connect(widget.join['serverUrl'] as String, widget.join['token'] as String);
      if (!mounted) return;
      setState(() => _connecting = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = 'Could not connect to the class. Check the connection and try again.';
        });
      }
    }
  }

  Future<void> _toggleMic() async {
    final local = _room.localParticipant;
    if (local == null) return;
    await local.setMicrophoneEnabled(!local.isMicrophoneEnabled());
    if (mounted) setState(() {});
  }

  Future<void> _toggleCamera() async {
    final local = _room.localParticipant;
    if (local == null) return;
    await local.setCameraEnabled(!local.isCameraEnabled());
    if (mounted) setState(() {});
  }

  /// Android shares the screen only from a foreground service, so that starts first and stops after.
  Future<void> _toggleShare() async {
    final local = _room.localParticipant;
    if (local == null) return;
    final messenger = ScaffoldMessenger.of(context);
    if (local.isScreenShareEnabled()) {
      await local.setScreenShareEnabled(false);
      await _stopBackground();
      if (mounted) setState(() {});
      return;
    }
    try {
      if (!await rtc.Helper.requestCapturePermission()) return;
      final ready = await FlutterBackground.initialize(
        androidConfig: const FlutterBackgroundAndroidConfig(
          notificationTitle: 'SarasVidya',
          notificationText: 'Sharing your screen with the class',
          notificationImportance: AndroidNotificationImportance.normal,
          notificationIcon: AndroidResource(name: 'ic_launcher', defType: 'mipmap'),
        ),
      );
      if (ready && !FlutterBackground.isBackgroundExecutionEnabled) await FlutterBackground.enableBackgroundExecution();
      await local.setScreenShareEnabled(true);
    } catch (e) {
      await _stopBackground();
      messenger.showSnackBar(const SnackBar(content: Text('Could not share the screen.')));
    }
    if (mounted) setState(() {});
  }

  Future<void> _stopBackground() async {
    try {
      if (FlutterBackground.isBackgroundExecutionEnabled) await FlutterBackground.disableBackgroundExecution();
    } catch (_) {
      // Nothing was running.
    }
  }

  Future<void> _leave() async {
    final navigator = Navigator.of(context);
    _leaving = true;
    await _room.disconnect();
    navigator.pop();
  }

  void _openPeople() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => LiveHostPanel(api: context.read<AuthService>().api.dio, liveSessionId: _liveSessionId),
    );
  }

  /// Ends the class for everyone: the server closes the room, which disconnects every student.
  Future<void> _endClass() async {
    final api = context.read<AuthService>().api.dio;
    final messenger = ScaffoldMessenger.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('End the class for everyone?'),
        content: const Text('Every student is taken out of the room and attendance is worked out.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFBA1A1A)),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('End class'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await api.post('/api/liveclass/sessions/$_liveSessionId/end');
      await _leave();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not end the class.'))));
    }
  }

  /// Leave quietly, or for a host: leave and keep the class going, or end it for everyone.
  Future<void> _onLeavePressed() async {
    if (!_host) return _leave();
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Leave'),
            subtitle: const Text('The class keeps running; you can join again.'),
            onTap: () => Navigator.pop(c, 'leave'),
          ),
          ListTile(
            leading: const Icon(Icons.stop_circle_outlined, color: Color(0xFFBA1A1A)),
            title: const Text('End class for everyone', style: TextStyle(color: Color(0xFFBA1A1A))),
            onTap: () => Navigator.pop(c, 'end'),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (choice == 'leave') await _leave();
    if (choice == 'end') await _endClass();
  }

  void _onMonitor() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final monitor = widget.monitor;
    if (monitor == null) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) monitor.wentAway();
    if (state == AppLifecycleState.resumed) monitor.cameBack();
  }

  @override
  void dispose() {
    if (widget.monitor != null) {
      WidgetsBinding.instance.removeObserver(this);
      widget.monitor!.removeListener(_onMonitor);
      _monitorView?.srcObject = null;
      _monitorView?.dispose();
      widget.monitor!.dispose();
    }
    _events.dispose();
    _stopBackground();
    _room.disconnect();
    _room.dispose();
    super.dispose();
  }

  /// A screen share comes first: it is what the trainer wants everyone to look at.
  VideoTrack? _videoOf(Participant p) {
    VideoTrack? camera;
    for (final pub in p.videoTrackPublications) {
      final track = pub.track;
      if (track is! VideoTrack || pub.muted) continue;
      if (pub.isScreenShare) return track;
      camera ??= track;
    }
    return camera;
  }

  /// Who fills the big area: whoever shares their screen, else someone talking with video, else anyone with video.
  Participant? _stageOf(List<Participant> people) {
    for (final p in people) {
      if (p.videoTrackPublications.any((t) => t.isScreenShare && !t.muted && t.track != null)) return p;
    }
    final withVideo = people.where((p) => _videoOf(p) != null && p is RemoteParticipant).toList();
    return withVideo.where((p) => p.isSpeaking).firstOrNull ?? withVideo.firstOrNull ?? people.whereType<RemoteParticipant>().firstOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final local = _room.localParticipant;
    final people = <Participant>[
      ..._room.remoteParticipants.values,
      if (local != null) local,
    ];
    final stage = _stageOf(people);
    final others = people.where((p) => !identical(p, stage)).toList();
    final title = widget.join['topic'] as String? ?? widget.join['courseTitle'] as String? ?? 'Live class';

    Widget body;
    if (_connecting) {
      body = const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        CircularProgressIndicator(color: Colors.white),
        SizedBox(height: 16),
        Text('Joining the class...', style: TextStyle(color: Colors.white70)),
      ]));
    } else if (_error != null || _ended != null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(_ended != null ? Icons.event_available : Icons.wifi_off, size: 48, color: Colors.white70),
            const SizedBox(height: 12),
            Text(_ended ?? _error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back to classes')),
          ]),
        ),
      );
    } else {
      body = Column(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: stage == null
                ? const Center(child: Text('Waiting for the trainer...', style: TextStyle(color: Colors.white70)))
                : _Tile(participant: stage, video: _videoOf(stage), isMe: identical(stage, local), fit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitContain),
          ),
        ),
        if (others.isNotEmpty)
          SizedBox(
            height: 104,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              itemCount: others.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) => SizedBox(
                width: 128,
                child: _Tile(participant: others[i], video: _videoOf(others[i]), isMe: identical(others[i], local)),
              ),
            ),
          ),
      ]);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        backgroundColor: const Color(0xFF121212),
        foregroundColor: Colors.white,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
          if (!_connecting && _error == null && _ended == null)
            Text('${people.length} in class', style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ]),
      ),
      body: widget.monitor == null || _error != null || _ended != null ? body : Stack(children: [body, ..._monitorOverlay()]),
      bottomNavigationBar: _error != null || _ended != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  _ControlButton(
                    icon: local?.isMicrophoneEnabled() == true ? Icons.mic : Icons.mic_off,
                    label: _canMic ? 'Mic' : 'Mic off',
                    on: local?.isMicrophoneEnabled() == true,
                    onPressed: _canMic && !_connecting ? _toggleMic : null,
                  ),
                  _ControlButton(
                    icon: local?.isCameraEnabled() == true ? Icons.videocam : Icons.videocam_off,
                    label: _canCamera ? 'Camera' : 'Camera off',
                    on: local?.isCameraEnabled() == true,
                    onPressed: _canCamera && !_connecting ? _toggleCamera : null,
                  ),
                  if (_canShare)
                    _ControlButton(
                      icon: local?.isScreenShareEnabled() == true ? Icons.stop_screen_share : Icons.screen_share_outlined,
                      label: local?.isScreenShareEnabled() == true ? 'Stop share' : 'Share',
                      on: local?.isScreenShareEnabled() == true,
                      onPressed: _connecting ? null : _toggleShare,
                    ),
                  if (_host) _ControlButton(icon: Icons.people_outline, label: 'People', onPressed: _connecting ? null : _openPeople),
                  _ControlButton(icon: Icons.call_end, label: _host ? 'Leave / End' : 'Leave', danger: true, onPressed: _onLeavePressed),
                ]),
              ),
            ),
    );
  }
}

extension on _LiveRoomScreenState {
  /// The student's own camera in a corner (so they can see they are in view) and the website's warnings.
  List<Widget> _monitorOverlay() {
    final m = widget.monitor!;
    final view = _monitorView;
    final banner = !m.showWarning
        ? null
        : m.awayNotice != null
            ? 'You left the class for ${m.awayNotice} seconds. Please stay in the class.'
            : m.warn
                ? (m.status == 'off' ? 'Please keep your camera on.' : m.warningMessage)
                : m.micProblem
                    ? 'Please keep your microphone allowed and on.'
                    : null;
    final (dot, label) = switch (m.status) {
      'ok' => (Colors.greenAccent, 'Monitoring on'),
      'no-face' => (Colors.amber, 'Face not visible'),
      'multiple-faces' => (Colors.amber, 'More than one face'),
      'off' => (Colors.redAccent, 'Camera off'),
      _ => (Colors.white54, 'Starting check'),
    };
    return [
      Positioned(
        right: 10,
        top: 10,
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 96,
              height: 128,
              color: Colors.black,
              child: view == null ? null : rtc.RTCVideoView(view, mirror: true, objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
            ),
          ),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.circle, size: 8, color: dot),
              const SizedBox(width: 4),
              Text(label, style: const TextStyle(color: Colors.white, fontSize: 11)),
            ]),
          ),
        ]),
      ),
      if (banner != null)
        Positioned(
          left: 12,
          right: 120,
          top: 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFFFFF3CD), borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFF59E0B))),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded, color: Color(0xFF92400E), size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(banner, style: const TextStyle(color: Color(0xFF78350F), fontSize: 13, fontWeight: FontWeight.w500))),
            ]),
          ),
        ),
    ];
  }
}

class _ControlButton extends StatelessWidget {
  const _ControlButton({required this.icon, required this.label, this.onPressed, this.on = false, this.danger = false});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool on;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final bg = danger ? const Color(0xFFBA1A1A) : on ? Colors.white : const Color(0xFF3A3A3A);
    final fg = danger ? Colors.white : on ? const Color(0xFF231917) : Colors.white;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      IconButton.filled(
        style: IconButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          disabledBackgroundColor: const Color(0xFF2A2A2A),
          disabledForegroundColor: Colors.white38,
          minimumSize: const Size(56, 56),
        ),
        onPressed: onPressed,
        icon: Icon(icon),
        tooltip: label,
      ),
      const SizedBox(height: 4),
      Text(label, style: TextStyle(fontSize: 12, color: onPressed == null ? Colors.white38 : Colors.white70)),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.participant, required this.video, required this.isMe, this.fit = rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover});

  final Participant participant;
  final VideoTrack? video;
  final bool isMe;
  final rtc.RTCVideoViewObjectFit fit;

  @override
  Widget build(BuildContext context) {
    final name = participant.name.isNotEmpty ? participant.name : participant.identity;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black87,
          border: participant.isSpeaking ? Border.all(color: Colors.greenAccent, width: 3) : null,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Stack(fit: StackFit.expand, children: [
          if (video != null)
            VideoTrackRenderer(video!, fit: fit)
          else
            const Center(child: Icon(Icons.person, size: 48, color: Colors.white54)),
          Positioned(
            left: 6,
            bottom: 6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
              child: Text(isMe ? '$name (you)' : name, style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
          ),
        ]),
      ),
    );
  }
}
