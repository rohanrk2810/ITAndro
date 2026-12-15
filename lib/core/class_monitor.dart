import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:path_provider/path_provider.dart';

/// The camera, face, microphone and leave-the-app checks the website runs in a monitored live class, done the
/// same way on the phone. Faces are counted on the phone itself; only short notes go to the server, never a
/// picture. The server keeps the log, takes the time off attendance and removes a student after repeated
/// serious notes, exactly as for the website.
class ClassMonitor extends ChangeNotifier {
  ClassMonitor({required this.api, required this.classSessionId, required this.settings});

  final Dio api;
  final int classSessionId;

  /// What applies to this class: GET /api/liveclass/class-sessions/{id}/monitoring.
  final Map<String, dynamic> settings;

  static const _checkEvery = Duration(milliseconds: 1500);
  static const _escalateAfterSeconds = 60;
  static const _minAwaySeconds = 5;

  bool get faceCheck => settings['faceVisibility'] == true;
  bool get micRequired => settings['microphoneRequired'] == true;
  bool get tabCheck => settings['tabSwitchCheck'] == true;
  bool get showWarning => settings['showWarning'] == true;
  int get warningAfterSeconds => (settings['warningAfterSeconds'] as num?)?.toInt() ?? 10;
  String get warningMessage {
    final m = settings['warningMessage'] as String?;
    return m == null || m.trim().isEmpty ? 'Please sit properly and keep your face visible.' : m;
  }

  rtc.MediaStream? camera;
  rtc.MediaStream? _mic;
  FaceDetector? _detector;
  Timer? _timer;
  bool _checking = false;
  int _failedFrames = 0;

  /// 'starting', 'ok', 'no-face', 'multiple-faces', 'off' or 'no-detector'.
  String status = 'starting';

  /// True while the student should be asked to sit properly (face gone long enough, or camera off).
  bool warn = false;
  bool micProblem = false;

  /// Seconds of the latest time away from the app, shown for a few seconds after coming back.
  int? awayNotice;
  Timer? _awayTimer;
  DateTime? _awaySince;

  DateTime? _missingSince;
  bool _reportedAbsence = false;
  bool _escalated = false;
  int _multiple = 0;
  bool _reportedMultiple = false;
  bool _cameraReportedOff = false;
  bool _disposed = false;

  /// Opens the camera (and the microphone when required). Throws a [MonitorProblem] the student can act on.
  Future<void> start() async {
    try {
      camera = await rtc.navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {'facingMode': 'user', 'width': 640, 'height': 480, 'frameRate': 15},
      });
    } catch (_) {
      throw const MonitorProblem('The camera could not be opened. Allow Sprint IT Academy to use the camera in the phone settings, then try again.');
    }
    if (micRequired) {
      try {
        _mic = await rtc.navigator.mediaDevices.getUserMedia({'audio': true, 'video': false});
      } catch (_) {
        await _stopStreams();
        throw const MonitorProblem('The microphone could not be opened. Allow Sprint IT Academy to use the microphone, then try again.');
      }
      for (final t in _mic!.getAudioTracks()) {
        t.onEnded = () => _micOff();
      }
    }
    for (final t in camera!.getVideoTracks()) {
      t.onEnded = () => _cameraOff('The camera stopped');
    }
    if (faceCheck) {
      _detector = FaceDetector(options: FaceDetectorOptions(performanceMode: FaceDetectorMode.fast, minFaceSize: 0.15));
      _timer = Timer.periodic(_checkEvery, (_) => _check());
    }
    status = faceCheck ? 'starting' : 'ok';
    notifyListeners();
  }

  void _report(String type, {int? seconds, String? detail}) {
    // A lost note is not worth interrupting the class for; the next check reports again.
    api.post('/api/liveclass/class-sessions/$classSessionId/monitoring/events', data: {
      'type': type,
      if (seconds != null) 'durationSeconds': seconds,
      if (detail != null) 'detail': detail,
    }).then((_) {}, onError: (_) {});
  }

  void _cameraOff(String detail) {
    if (_cameraReportedOff || _disposed) return;
    _cameraReportedOff = true;
    status = 'off';
    warn = true;
    _report('CAMERA_DISABLED', detail: detail);
    notifyListeners();
  }

  void _micOff() {
    if (micProblem || _disposed) return;
    micProblem = true;
    _report('MICROPHONE_DISABLED', detail: 'The microphone stopped');
    notifyListeners();
  }

  Future<void> _check() async {
    if (_checking || _disposed || _awaySince != null) return;
    final track = camera?.getVideoTracks().firstOrNull;
    if (track == null) return;
    if (!track.enabled) return _cameraOff('The camera is off');
    _checking = true;
    try {
      int faces;
      try {
        await track.captureFrame();
        faces = await _countFaces();
      } catch (_) {
        // Three missed pictures in a row: the camera is not sending any.
        if (++_failedFrames >= 3) _cameraOff('The camera stopped sending pictures');
        return;
      }
      _failedFrames = 0;
      _cameraReportedOff = false;
      _onFaces(faces);
    } finally {
      _checking = false;
    }
  }

  /// The frame flutter_webrtc just wrote, run through the on-phone face detector.
  Future<int> _countFaces() async {
    final path = await _framePath();
    final faces = await _detector!.processImage(InputImage.fromFilePath(path));
    return faces.length;
  }

  String? _frame;

  /// flutter_webrtc writes each captured frame to this file in the app's temporary folder.
  Future<String> _framePath() async => _frame ??= '${(await getTemporaryDirectory()).path}/captureFrame.png';

  void _onFaces(int faces) {
    final now = DateTime.now();
    if (faces == 0) {
      _missingSince ??= now;
      final gone = now.difference(_missingSince!).inSeconds;
      if (gone >= warningAfterSeconds) {
        status = 'no-face';
        warn = true;
        if (!_reportedAbsence) {
          _reportedAbsence = true;
          _report('FACE_NOT_DETECTED', seconds: gone, detail: 'Face not visible');
        } else if (!_escalated && gone >= _escalateAfterSeconds) {
          _escalated = true;
          _report('FACE_NOT_DETECTED', seconds: gone, detail: 'Face still not visible');
        }
      } else if (status == 'starting') {
        status = 'ok';
      }
      notifyListeners();
      return;
    }
    // A face is back (or there are several): close out any absence.
    if (_missingSince != null && _reportedAbsence) {
      _report('FACE_RESTORED', seconds: now.difference(_missingSince!).inSeconds);
    }
    _missingSince = null;
    _reportedAbsence = false;
    _escalated = false;
    warn = false;
    if (faces > 1) {
      _multiple++;
      if (_multiple >= 3 && !_reportedMultiple) {
        _reportedMultiple = true;
        status = 'multiple-faces';
        _report('MULTIPLE_FACES', detail: '$faces faces in view');
      }
    } else {
      _multiple = 0;
      _reportedMultiple = false;
      status = 'ok';
    }
    notifyListeners();
  }

  /// The app went to the background (home button, another app, a call).
  void wentAway() {
    if (tabCheck) _awaySince ??= DateTime.now();
  }

  void cameBack() {
    final since = _awaySince;
    _awaySince = null;
    // Time away does not count towards a missing face: the camera is paused while the app is hidden.
    _missingSince = null;
    if (since == null) return;
    final seconds = DateTime.now().difference(since).inSeconds;
    if (seconds < _minAwaySeconds) return;
    _report('TAB_AWAY', seconds: seconds, detail: 'Left the class app');
    awayNotice = seconds;
    _awayTimer?.cancel();
    _awayTimer = Timer(const Duration(seconds: 8), () {
      awayNotice = null;
      if (!_disposed) notifyListeners();
    });
    notifyListeners();
  }

  Future<void> _stopStreams() async {
    for (final s in [camera, _mic]) {
      if (s == null) continue;
      for (final t in s.getTracks()) {
        await t.stop();
      }
      await s.dispose();
    }
    camera = null;
    _mic = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _awayTimer?.cancel();
    _detector?.close();
    _stopStreams();
    super.dispose();
  }
}

class MonitorProblem implements Exception {
  const MonitorProblem(this.message);
  final String message;
  @override
  String toString() => message;
}
