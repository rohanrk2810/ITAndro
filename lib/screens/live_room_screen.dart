import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_background/flutter_background.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/class_monitor.dart';
import '../widgets/live_question_panel.dart';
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

  /// The stage alone, sideways and edge to edge, for reading what the trainer shares.
  bool _full = false;

  /// Where the student has dragged their monitoring preview, and whether they shrank it to a dot.
  Offset? _previewAt;
  bool _previewSmall = false;

  /// Bumped when the room says a question was asked or closed, so the question panel checks at once.
  final _questionTick = ValueNotifier<int>(0);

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
      ..on<DataReceivedEvent>((e) {
        if (e.topic == 'live-question' || e.topic == 'live-question-closed') _questionTick.value++;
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
          notificationTitle: 'Sprint IT Academy',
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

  /// For the overlay helpers below, which live outside the State class.
  void _update(VoidCallback change) => setState(change);

  Future<void> _setFull(bool full) async {
    setState(() {
      _full = full;
      // The monitoring preview would sit on the trainer's slides, so it starts as a dot; a tap brings it back.
      if (full) _previewSmall = true;
    });
    await SystemChrome.setEnabledSystemUIMode(full ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(
        full ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight] : const <DeviceOrientation>[]);
  }

  @override
  void dispose() {
    if (_full) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    }
    _questionTick.dispose();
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

  /// The camera alone, for the sharer's face while their screen fills the big area.
  VideoTrack? _cameraOf(Participant p) {
    for (final pub in p.videoTrackPublications) {
      final track = pub.track;
      if (track is VideoTrack && !pub.muted && !pub.isScreenShare) return track;
    }
    return null;
  }

  /// Who fills the big area: whoever shares their screen, else someone talking with video, else anyone with video.
  Participant? _stageOf(List<Participant> people) {
    for (final p in people) {
      if (p.videoTrackPublications.any((t) => t.isScreenShare && !t.muted && t.track != null)) return p;
    }
    final withVideo = people.where((p) => _videoOf(p) != null && p is RemoteParticipant).toList();
    return withVideo.where((p) => p.isSpeaking).firstOrNull ??
        withVideo.firstOrNull ??
        people.whereType<RemoteParticipant>().firstOrNull;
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
    // While someone shares their screen, their camera stays visible as the first small tile, as on the website.
    final stageCamera = stage != null && _videoOf(stage)?.source == TrackSource.screenShareVideo ? _cameraOf(stage) : null;
    final strip = <Widget>[
      if (stage != null && stageCamera != null) _Tile(participant: stage, video: stageCamera, isMe: identical(stage, local)),
      for (final p in others) _Tile(participant: p, video: _videoOf(p), isMe: identical(p, local)),
    ];
    final title = widget.join['topic'] as String? ?? widget.join['courseTitle'] as String? ?? 'Live class';

    Widget body;
    if (_connecting) {
      body = const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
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
      final stageTile = stage == null
          ? const Center(child: Text('Waiting for the trainer...', style: TextStyle(color: Colors.white70)))
          : _Tile(
              participant: stage,
              video: _videoOf(stage),
              isMe: identical(stage, local),
              fit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
              square: _full,
            );
      body = _full
          // Full screen: only the stage, pinch to zoom into small text on a shared screen.
          ? Stack(children: [
              Positioned.fill(child: InteractiveViewer(maxScale: 5, child: stageTile)),
              Positioned(
                left: 12,
                top: 12,
                child: IconButton.filled(
                  tooltip: 'Exit full screen',
                  style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                  onPressed: () => _setFull(false),
                  icon: const Icon(Icons.fullscreen_exit),
                ),
              ),
            ])
          : Column(children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: GestureDetector(
                    onDoubleTap: stage == null ? null : () => _setFull(true),
                    child: Stack(children: [
                      Positioned.fill(child: stageTile),
                      if (stage != null)
                        Positioned(
                          right: 8,
                          bottom: 8,
                          child: IconButton.filled(
                            tooltip: 'Full screen',
                            style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                            onPressed: () => _setFull(true),
                            icon: const Icon(Icons.fullscreen),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
              if (strip.isNotEmpty)
                SizedBox(
                  height: 104,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                    itemCount: strip.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => SizedBox(width: 128, child: strip[i]),
                  ),
                ),
            ]);
    }

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: _full
          ? null
          : AppBar(
              backgroundColor: const Color(0xFF121212),
              foregroundColor: Colors.white,
              title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
                if (!_connecting && _error == null && _ended == null)
                  Text('${people.length} in class', style: const TextStyle(fontSize: 12, color: Colors.white70)),
              ]),
            ),
      body: _connecting || _error != null || _ended != null
          ? body
          : LayoutBuilder(
              builder: (context, box) => Stack(
                // The class fills the room. Without this the empty question panel sizes the stack to nothing: a black screen.
                fit: StackFit.expand,
                children: [
                Positioned.fill(child: body),
                if (!_host && context.read<AuthService>().user?.role == 'STUDENT')
                  LiveQuestionPanel(
                    api: context.read<AuthService>().api.dio,
                    classSessionId: (widget.join['classSessionId'] as num).toInt(),
                    trigger: _questionTick,
                  ),
                if (widget.monitor != null) ..._monitorOverlay(box.biggest),
              ]),
            ),
      bottomNavigationBar: _full || _error != null || _ended != null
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
                  if (_host)
                    _ControlButton(icon: Icons.people_outline, label: 'People', onPressed: _connecting ? null : _openPeople),
                  _ControlButton(
                      icon: Icons.call_end, label: _host ? 'Leave / End' : 'Leave', danger: true, onPressed: _onLeavePressed),
                ]),
              ),
            ),
    );
  }
}

extension on _LiveRoomScreenState {
  /// The student's own camera in a corner (so they can see they are in view) and the website's warnings.
  List<Widget> _monitorOverlay(Size area) {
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
    final w = _previewSmall ? 44.0 : 96.0;
    final h = _previewSmall ? 44.0 : 150.0;
    final at = _previewAt ?? Offset(area.width - w - 10, 10);
    final left = at.dx.clamp(0.0, (area.width - w).clamp(0.0, double.infinity));
    final top = at.dy.clamp(0.0, (area.height - h).clamp(0.0, double.infinity));
    return [
      // The student's own preview: drag it anywhere, or shrink it to a dot to see more of the class.
      Positioned(
        left: left,
        top: top,
        child: GestureDetector(
          onPanUpdate: (d) => _update(() => _previewAt = Offset(left + d.delta.dx, top + d.delta.dy)),
          onTap: _previewSmall ? () => _update(() => _previewSmall = false) : null,
          child: _previewSmall
              ? Container(
                  width: 44,
                  height: 44,
                  decoration:
                      BoxDecoration(color: Colors.black87, shape: BoxShape.circle, border: Border.all(color: dot, width: 3)),
                  child: const Icon(Icons.face_retouching_natural, color: Colors.white, size: 22),
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 96,
                      height: 128,
                      color: Colors.black,
                      child: Stack(children: [
                        if (view != null)
                          Positioned.fill(
                            child: rtc.RTCVideoView(view,
                                mirror: true, objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
                          ),
                        Positioned(
                          right: 0,
                          top: 0,
                          child: GestureDetector(
                            onTap: () => _update(() => _previewSmall = true),
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              color: Colors.black45,
                              child: const Icon(Icons.close_fullscreen, size: 16, color: Colors.white),
                            ),
                          ),
                        ),
                      ]),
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
      ),
      if (banner != null)
        Positioned(
          left: 12,
          right: 12,
          top: _full ? 64 : 10,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
                color: const Color(0xFFFFF3CD),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFF59E0B))),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded, color: Color(0xFF92400E), size: 20),
              const SizedBox(width: 8),
              Expanded(
                  child:
                      Text(banner, style: const TextStyle(color: Color(0xFF78350F), fontSize: 13, fontWeight: FontWeight.w500))),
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
    final bg = danger
        ? const Color(0xFFBA1A1A)
        : on
            ? Colors.white
            : const Color(0xFF3A3A3A);
    final fg = danger
        ? Colors.white
        : on
            ? const Color(0xFF231917)
            : Colors.white;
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
  const _Tile({
    required this.participant,
    required this.video,
    required this.isMe,
    this.fit = rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
    this.square = false,
  });

  final Participant participant;
  final VideoTrack? video;
  final bool isMe;
  final rtc.RTCVideoViewObjectFit fit;

  /// Full screen: no rounded corners or name, nothing in the way of the picture.
  final bool square;

  @override
  Widget build(BuildContext context) {
    final name = participant.name.isNotEmpty ? participant.name : participant.identity;
    return ClipRRect(
      borderRadius: BorderRadius.circular(square ? 0 : 10),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black87,
          border: participant.isSpeaking ? Border.all(color: Colors.greenAccent, width: 3) : null,
          borderRadius: BorderRadius.circular(square ? 0 : 10),
        ),
        child: Stack(fit: StackFit.expand, children: [
          if (video != null)
            VideoTrackRenderer(video!, fit: fit)
          else
            const Center(child: Icon(Icons.person, size: 48, color: Colors.white54)),
          if (!square)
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
