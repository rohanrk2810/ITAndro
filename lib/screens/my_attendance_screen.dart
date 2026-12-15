import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:geolocator/geolocator.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/neu.dart';

/// A staff member's own attendance: check in and out from this phone, and this month's days. When HR has made
/// attendance app only, the server also wants where the phone is, a selfie and this phone's id; this screen sends
/// whatever the policy asks for. The server makes the decision, this screen only collects.
class MyAttendanceScreen extends StatefulWidget {
  const MyAttendanceScreen({super.key});

  @override
  State<MyAttendanceScreen> createState() => _MyAttendanceScreenState();
}

class _MyAttendanceScreenState extends State<MyAttendanceScreen> {
  static const _deviceKey = 'itilms.deviceId';

  Map<String, dynamic>? _policy;
  Map<String, dynamic>? _day;
  List<dynamic> _month = const [];
  String? _error;
  String? _busy;

  Dio get _api => context.read<AuthService>().api.dio;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final now = DateTime.now();
      final results = await Future.wait([
        _api.get('/api/hr/me/attendance-policy'),
        _api.get('/api/hr/me/day'),
        _api.get('/api/hr/me/attendance', queryParameters: {'year': now.year, 'month': now.month}),
      ]);
      if (!mounted) return;
      setState(() {
        _policy = Map<String, dynamic>.from(results[0].data as Map);
        _day = Map<String, dynamic>.from(results[1].data as Map);
        _month = (results[2].data as List).reversed.toList();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e, 'Your attendance could not be loaded.'));
    }
  }

  bool _rule(String key) => _policy?[key] == true;

  /// A random id made once and kept in secure storage: the phone HR sees registered. A reinstall makes a new one.
  Future<String> _deviceId() async {
    const storage = FlutterSecureStorage();
    var id = await storage.read(key: _deviceKey);
    if (id == null) {
      final r = Random.secure();
      id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      await storage.write(key: _deviceKey, value: id);
    }
    return id;
  }

  Future<Position> _position() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const _Problem('Turn on location (GPS) and try again.');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
      throw const _Problem('Allow Sprint IT Academy to use your location in the phone settings, then try again.');
    }
    final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 25)));
    if (pos.isMocked) {
      throw const _Problem('A fake-location app is on. Turn it off to check in.');
    }
    return pos;
  }

  Future<int> _uploadSelfie(Uint8List png) async {
    final res = await _api.post('/api/files',
        queryParameters: {'category': 'ATTENDANCE_SELFIE'},
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(png, filename: 'selfie.png', contentType: DioMediaType('image', 'png')),
        }));
    return (res.data as Map)['id'] as int;
  }

  Future<void> _checkIn({required bool wfh}) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final body = <String, dynamic>{'workFromHome': wfh, 'client': 'APP', 'deviceName': 'Android phone'};
      setState(() => _busy = 'Getting your phone ready…');
      body['deviceId'] = await _deviceId();
      if (_rule('requireLocation') || (_rule('appOnly') && _policy?['officeLat'] != null)) {
        setState(() => _busy = 'Finding your location…');
        try {
          final pos = await _position();
          body['latitude'] = pos.latitude;
          body['longitude'] = pos.longitude;
          body['accuracy'] = pos.accuracy.round();
        } on _Problem {
          // Working from home does not need the location; at the office it does.
          if (!wfh && _rule('requireLocation')) rethrow;
        }
      }
      if (_rule('appOnly') && _rule('requireSelfie')) {
        setState(() => _busy = null);
        final png = await navigator.push<Uint8List>(MaterialPageRoute(builder: (_) => const _SelfieScreen()));
        if (png == null) return;
        setState(() => _busy = 'Sending your selfie…');
        body['selfieFileId'] = await _uploadSelfie(png);
      }
      setState(() => _busy = 'Checking in…');
      await _api.post('/api/hr/me/check-in', data: body);
      messenger.showSnackBar(SnackBar(content: Text(wfh ? 'Checked in, working from home' : 'Checked in')));
      await _load();
    } on _Problem catch (p) {
      messenger.showSnackBar(SnackBar(content: Text(p.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _checkOut() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = 'Checking out…');
    try {
      await _api.post('/api/hr/me/check-out', data: {'deviceId': await _deviceId(), 'client': 'APP'});
      messenger.showSnackBar(const SnackBar(content: Text('Checked out')));
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  static String _time(String? iso) {
    if (iso == null) return '—';
    final t = DateTime.parse(iso).toLocal();
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  }

  static String _minutes(num m) => m >= 60 ? '${m ~/ 60} h ${(m % 60).toInt()} min' : '${m.toInt()} min';

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return ListView(padding: const EdgeInsets.all(24), children: [
        Text(_error!, style: TextStyle(color: AppColors.onSurfaceVariant)),
        const SizedBox(height: 16),
        NeuButton(label: 'Try again', icon: Icons.refresh, onPressed: _load),
      ]);
    }
    final day = _day;
    if (day == null) return const Center(child: CircularProgressIndicator());
    final a = day['attendance'] as Map?;
    final shift = day['shift'] as Map?;
    final checkedIn = a?['checkIn'] != null;
    final checkedOut = a?['checkOut'] != null;

    final rules = <String>[
      if (_rule('appOnly')) 'Attendance is marked from this app only',
      if (_rule('appOnly') && _rule('requireLocation')) 'Be within ${_policy!['radiusM']} m of the office',
      if (_rule('appOnly') && _rule('requireSelfie')) 'A selfie with each check-in',
      if (_rule('appOnly') && _rule('bindDevice')) 'Only your registered phone',
      if (_rule('appOnly') && _rule('wfhNeedsApproval')) 'Work from home needs HR approval',
    ];

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        children: [
          NeuBox(
            distance: 8,
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              NeuLabel('Today · ${dayLabel(day['today'] as String?)}'),
              const SizedBox(height: 6),
              if (shift != null)
                Text('Shift ${shift['name']}: ${clock12(shift['startTime'] as String?)} to ${clock12(shift['endTime'] as String?)}',
                    style: TextStyle(color: AppColors.onSurfaceVariant)),
              if (day['holidayName'] != null)
                Text('Holiday: ${day['holidayName']}', style: TextStyle(color: AppColors.onSurfaceVariant)),
              if (day['workingDay'] == false && day['holidayName'] == null)
                Text('Weekly off', style: TextStyle(color: AppColors.onSurfaceVariant)),
              if (day['onLeave'] == true) Text('You are on approved leave', style: TextStyle(color: AppColors.onSurfaceVariant)),
              const SizedBox(height: 14),
              if (checkedIn)
                Text(
                  'In ${_time(a!['checkIn'] as String?)}'
                  '${checkedOut ? '  ·  Out ${_time(a['checkOut'] as String?)}  ·  ${_minutes(a['workedMinutes'] as num? ?? 0)}' : ''}',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.onSurface),
                ),
              if (checkedIn && a!['workFromHome'] == true)
                Text('Work from home${a['wfhStatus'] != null ? ' (${(a['wfhStatus'] as String).toLowerCase()})' : ''}',
                    style: TextStyle(color: AppColors.onSurfaceVariant)),
              if (checkedIn && a!['distanceM'] != null)
                Text('${a['distanceM']} m from the office', style: TextStyle(color: AppColors.onSurfaceVariant)),
              if (checkedIn && (a!['lateMinutes'] as num? ?? 0) > 0)
                Text('Late by ${a['lateMinutes']} min', style: TextStyle(color: AppColors.error)),
              const SizedBox(height: 14),
              if (_busy != null)
                Row(children: [
                  const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 12),
                  Text(_busy!),
                ])
              else if (!checkedIn) ...[
                SizedBox(
                  width: double.infinity,
                  child: NeuButton(label: 'Check in', icon: Icons.login, primary: true, onPressed: () => _checkIn(wfh: false)),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: NeuButton(label: 'Check in (work from home)', icon: Icons.home_work_outlined,
                      onPressed: () => _checkIn(wfh: true)),
                ),
              ] else if (!checkedOut)
                SizedBox(
                  width: double.infinity,
                  child: NeuButton(label: 'Check out', icon: Icons.logout, primary: true, onPressed: _checkOut),
                ),
            ]),
          ),
          if (rules.isNotEmpty) ...[
            const SizedBox(height: 16),
            for (final r in rules)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(children: [
                  Icon(Icons.check_circle_outline, size: 16, color: AppColors.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(child: Text(r, style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant))),
                ]),
              ),
          ],
          const SizedBox(height: 24),
          const NeuLabel('This month'),
          const SizedBox(height: 8),
          if (_month.isEmpty)
            Text('No days yet.', style: TextStyle(color: AppColors.onSurfaceVariant))
          else
            NeuBox(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(children: [
                for (final d in _month.cast<Map>())
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(dayLabel(d['date'] as String?)),
                    subtitle: Text([
                      '${_time(d['checkIn'] as String?)} to ${_time(d['checkOut'] as String?)}',
                      if (d['workFromHome'] == true) 'WFH${d['wfhStatus'] != null ? ' ${(d['wfhStatus'] as String).toLowerCase()}' : ''}',
                      if ((d['lateMinutes'] as num? ?? 0) > 0) 'late ${d['lateMinutes']} min',
                    ].join(' · ')),
                    trailing: Text((d['workedMinutes'] as num? ?? 0) > 0 ? _minutes(d['workedMinutes'] as num) : ''),
                  ),
              ]),
            ),
          const SizedBox(height: 12),
          Text('Forgot to check in or out? Ask for a correction on the website, under My attendance.',
              style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
        ],
      ),
    );
  }
}

class _Problem implements Exception {
  const _Problem(this.message);
  final String message;
}

/// The front camera, full screen. Take a picture; it is kept only when the phone finds exactly one face in it.
class _SelfieScreen extends StatefulWidget {
  const _SelfieScreen();

  @override
  State<_SelfieScreen> createState() => _SelfieScreenState();
}

class _SelfieScreenState extends State<_SelfieScreen> {
  final _view = rtc.RTCVideoRenderer();
  rtc.MediaStream? _camera;
  FaceDetector? _detector;
  String? _message;
  bool _taking = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    await _view.initialize();
    try {
      final camera = await rtc.navigator.mediaDevices.getUserMedia({
        'audio': false,
        'video': {'facingMode': 'user', 'width': 640, 'height': 480, 'frameRate': 15},
      });
      if (!mounted) {
        await _stop(camera);
        return;
      }
      _camera = camera;
      _view.srcObject = camera;
      _detector = FaceDetector(options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate, minFaceSize: 0.15));
      setState(() {});
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'The camera could not be opened. Allow Sprint IT Academy to use the camera in the phone settings.');
      }
    }
  }

  Future<void> _take() async {
    final track = _camera?.getVideoTracks().firstOrNull;
    if (track == null || _detector == null) return;
    setState(() {
      _taking = true;
      _message = null;
    });
    try {
      final buffer = await track.captureFrame();
      // flutter_webrtc also writes the frame here, which the face detector reads.
      final path = '${(await getTemporaryDirectory()).path}/captureFrame.png';
      final faces = await _detector!.processImage(InputImage.fromFilePath(path));
      if (faces.length != 1) {
        setState(() => _message = faces.isEmpty
            ? 'No face found. Face the camera in good light and try again.'
            : 'More than one face. Only you should be in the selfie.');
        return;
      }
      if (mounted) Navigator.of(context).pop(buffer.asUint8List());
    } catch (_) {
      if (mounted) setState(() => _message = 'The picture could not be taken. Try again.');
    } finally {
      if (mounted) setState(() => _taking = false);
    }
  }

  Future<void> _stop(rtc.MediaStream? s) async {
    for (final t in s?.getTracks() ?? const <rtc.MediaStreamTrack>[]) {
      await t.stop();
    }
    await s?.dispose();
  }

  @override
  void dispose() {
    _stop(_camera);
    _view.dispose();
    _detector?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Selfie'), backgroundColor: Colors.black, foregroundColor: Colors.white),
      body: Column(children: [
        Expanded(
          child: _camera == null
              ? Center(
                  child: _message == null
                      ? const CircularProgressIndicator()
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(_message!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                        ),
                )
              : rtc.RTCVideoView(_view, mirror: true, objectFit: rtc.RTCVideoViewObjectFit.RTCVideoViewObjectFitCover),
        ),
        if (_camera != null)
          Container(
            color: Colors.black,
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
            child: Column(children: [
              Text(_message ?? 'Keep your face in the frame, then take the selfie.',
                  textAlign: TextAlign.center, style: TextStyle(color: _message == null ? Colors.white70 : Colors.orangeAccent)),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _taking ? null : _take,
                  icon: _taking
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.camera_alt_outlined),
                  label: const Text('Take selfie'),
                ),
              ),
            ]),
          ),
      ]),
    );
  }
}
