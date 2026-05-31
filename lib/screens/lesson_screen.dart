import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/downloads.dart';
import '../core/env.dart';
import '../core/theme.dart';
import '../widgets/hosted_video.dart';
import '../widgets/neu.dart';
import '../widgets/offline_video.dart';

/// Every lesson of a course in order, each with its module's position, so the player can step through them.
List<({Map<String, dynamic> lesson, int module})> flattenLessons(Map<String, dynamic> detail) => [
      for (final (i, m) in ((detail['modules'] as List?) ?? const []).indexed)
        for (final l in ((m as Map)['lessons'] as List? ?? const [])) (lesson: l as Map<String, dynamic>, module: i + 1),
    ];

/// The YouTube, Vimeo or Google Drive page for a lesson link, or null for a plain video file. Mirrors the web app's
/// toEmbedUrl: these play in their own app, never in our player.
bool isHostedVideo(String url) {
  final host = Uri.tryParse(url)?.host.replaceFirst('www.', '').replaceFirst('m.', '') ?? '';
  return host == 'youtu.be' || host == 'youtube.com' || host == 'vimeo.com' || host == 'drive.google.com';
}

/// One lesson of a course, with the rest of the course's lessons below it and Previous / Next at the bottom.
/// Video files play here and report watch time; YouTube, Vimeo and Drive play here in their own player; PDFs open in a viewer app.
class LessonScreen extends StatefulWidget {
  const LessonScreen({super.key, required this.courseTitle, required this.detail, required this.lessonId});

  final String courseTitle;

  /// The course detail from GET /api/courses/{id}: modules with lessons, and whether the student is enrolled.
  final Map<String, dynamic> detail;
  final int lessonId;

  @override
  State<LessonScreen> createState() => _LessonScreenState();
}

class _LessonScreenState extends State<LessonScreen> {
  late final _all = flattenLessons(widget.detail);
  late int _index = _all.indexWhere((e) => (e.lesson['id'] as num).toInt() == widget.lessonId).clamp(0, _all.length - 1);
  bool _busy = false;

  bool get _enrolled => widget.detail['enrolled'] == true;
  Map<String, dynamic> get _lesson => _all[_index].lesson;

  /// A camera-watched video completes by itself on the website; this app has no camera check, so no button either.
  bool get _cameraWatched => _lesson['videoMonitoring'] == true && _lesson['completed'] != null;

  /// Read once: a video saves its last seconds while it closes, when this screen may already be gone.
  late final _api = context.read<AuthService>().api.dio;

  @override
  void initState() {
    super.initState();
    _api;
  }

  /// Saves progress for [lesson], named by the caller: a closing video belongs to the lesson it played, not the one now shown.
  Future<void> _save(Map<String, dynamic> lesson, {int? watchedSeconds, int? playedSeconds, int? durationSeconds, bool? completed}) async {
    await _api.post('/api/progress/lessons/${lesson['id']}', data: {
      if (watchedSeconds != null) 'watchedSeconds': watchedSeconds,
      if (playedSeconds != null) 'playedSeconds': playedSeconds,
      if (durationSeconds != null) 'durationSeconds': durationSeconds,
      if (completed != null) 'completed': completed,
    });
    if (completed == true) {
      lesson['completed'] = true;
      if (mounted) setState(() {});
    }
  }

  Future<void> _markComplete() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await _save(_lesson, completed: true);
      messenger.showSnackBar(const SnackBar(content: Text('Marked complete')));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _go(int i) {
    if (i < 0 || i >= _all.length) return;
    if (_all[i].lesson['accessible'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('This lesson is locked.')));
      return;
    }
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    if (_all.isEmpty) {
      return Scaffold(appBar: AppBar(title: Text(widget.courseTitle)), body: const Center(child: Text('This course has no lessons yet.')));
    }
    final l = _lesson;
    final done = l['completed'] == true;
    final text = l['textContent'] as String?;
    final minutes = l['durationMinutes'];
    final hasNext = _index < _all.length - 1;

    return Scaffold(
      appBar: AppBar(title: Text(widget.courseTitle, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Column(children: [
        _LessonMedia(
          key: ValueKey(l['id']),
          lesson: l,
          courseTitle: widget.courseTitle,
          cameraWatched: _cameraWatched,
          onProgress: ({watchedSeconds, playedSeconds, durationSeconds, completed}) => _save(l,
              watchedSeconds: watchedSeconds, playedSeconds: playedSeconds, durationSeconds: durationSeconds, completed: completed),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  NeuLabel('Module ${_all[_index].module} · Lesson ${_index + 1}', color: AppColors.primaryText),
                  const SizedBox(height: 4),
                  Text(l['title'] as String? ?? 'Lesson', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Text([_typeLabel(l['type'] as String?), if (minutes != null) '$minutes min'].join(' · '),
                        style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                    if (done) ...[
                      const SizedBox(width: 12),
                      Icon(Icons.check_circle, size: 16, color: AppColors.success),
                      const SizedBox(width: 4),
                      Text('Completed', style: TextStyle(fontSize: 13, color: AppColors.success, fontWeight: FontWeight.w500)),
                    ],
                  ]),
                  if (_cameraWatched && !done)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('Your trainer asked for this video to be watched through the camera. Watch it on the website or the desktop app to complete it.',
                          style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                    ),
                  if (l['codeLanguage'] != null && l['accessible'] == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('This lesson has a coding exercise. Open it on the website to write and run code.',
                          style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                    ),
                ]),
              ),
              if (l['accessible'] == true && text != null && text.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: SelectableText(text, style: const TextStyle(fontSize: 16, height: 1.5)),
                ),
              const Divider(height: 24),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
                child: Text('Lessons in this course', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
              ),
              for (final (i, e) in _all.indexed) _LessonRow(lesson: e.lesson, number: i + 1, current: i == _index, onTap: () => _go(i)),
            ],
          ),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          color: AppColors.surface,
          child: Row(children: [
            Expanded(child: NeuButton(label: 'Previous', onPressed: _index > 0 ? () => _go(_index - 1) : null)),
            const SizedBox(width: 16),
            Expanded(
              child: _enrolled && !done && !_cameraWatched && l['accessible'] == true
                  ? NeuButton(primary: true, label: 'Mark complete', busy: _busy, onPressed: _markComplete)
                  : NeuButton(primary: true, label: 'Next lesson', onPressed: hasNext ? () => _go(_index + 1) : null),
            ),
          ]),
        ),
      ),
    );
  }

  static String _typeLabel(String? type) => switch (type) {
        'VIDEO' => 'Video',
        'PDF' => 'PDF',
        'LINK' => 'Link',
        'NOTE' || 'TEXT' => 'Reading',
        _ => type ?? 'Lesson',
      };
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.lesson, required this.number, required this.current, required this.onTap});

  final Map<String, dynamic> lesson;
  final int number;
  final bool current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final done = lesson['completed'] == true;
    final locked = lesson['accessible'] != true;
    final minutes = lesson['durationMinutes'];
    return Material(
      color: current ? AppColors.surfaceContainer : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done ? AppColors.success.withOpacity(0.22) : current ? AppColors.primary : AppColors.surfaceContainer,
                ),
                child: locked
                    ? Icon(Icons.lock_outline, size: 14, color: AppColors.onSurfaceVariant)
                    : done
                        ? Icon(Icons.check, size: 16, color: AppColors.success)
                        : Text('$number',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: current ? Colors.white : AppColors.onSurfaceVariant)),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(lesson['title'] as String? ?? '',
                      style: TextStyle(fontSize: 15, fontWeight: current ? FontWeight.w500 : FontWeight.w400, color: locked ? AppColors.onSurfaceVariant : null)),
                  if (minutes != null) Text('$minutes min', style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

typedef VideoProgressSaver = Future<void> Function({int? watchedSeconds, int? playedSeconds, int? durationSeconds, bool? completed});

/// The box at the top: the video, a button for a PDF or link, a lock, or nothing for a reading lesson.
class _LessonMedia extends StatelessWidget {
  const _LessonMedia({super.key, required this.lesson, required this.courseTitle, required this.cameraWatched, required this.onProgress});

  final Map<String, dynamic> lesson;
  final String courseTitle;
  final bool cameraWatched;
  final VideoProgressSaver onProgress;

  Future<void> _openUrl(BuildContext context, String url) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!ok) messenger.showSnackBar(const SnackBar(content: Text('Could not open the link.')));
  }

  Future<void> _openPdf(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final dio = context.read<AuthService>().api.dio;
    messenger.showSnackBar(const SnackBar(content: Text('Opening the document...')));
    try {
      final problem = await downloadAndOpen(dio, '/api/files/${lesson['contentFileRef']}/download', '${lesson['title'] ?? 'lesson'}.pdf');
      if (problem != null) messenger.showSnackBar(SnackBar(content: Text(problem)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not open the document.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = lesson['type'] as String?;
    final url = lesson['contentUrl'] as String?;
    if (lesson['accessible'] != true) {
      return const _MediaBox(icon: Icons.lock_outline, text: 'This lesson is locked. Enrol in the course to open it.');
    }
    if (type == 'VIDEO' && url != null && url.isNotEmpty) {
      if (cameraWatched) {
        return const _MediaBox(icon: Icons.videocam_off_outlined, text: 'This video is watched through the camera on the website or desktop app.');
      }
      if (isHostedVideo(url)) {
        // YouTube, Vimeo and Google Drive play inside the app, in their own player, as on the website.
        final embed = embedUrl(url);
        if (embed != null) {
          return Column(mainAxisSize: MainAxisSize.min, children: [
            HostedVideoBox(embed: embed),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(children: [
                Expanded(
                  child: Text('Mark the lesson complete when you finish the video.',
                      style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                ),
                TextButton(onPressed: () => _openUrl(context, url), child: const Text('Open in app')),
              ]),
            ),
          ]);
        }
        final host = Uri.parse(url).host.contains('vimeo') ? 'Vimeo' : Uri.parse(url).host.contains('drive') ? 'Google Drive' : 'YouTube';
        return _MediaBox(icon: Icons.play_circle_outline, text: 'This video plays in $host.', action: 'Play video', onAction: () => _openUrl(context, url));
      }
      final title = lesson['title'] as String? ?? 'Lesson';
      return Column(mainAxisSize: MainAxisSize.min, children: [
        OfflineAwareVideo(
          offlineKey: 'lesson:${lesson['id']}',
          url: url,
          completed: lesson['completed'] == true,
          onProgress: onProgress,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: DownloadVideoButton(offlineKey: 'lesson:${lesson['id']}', url: url, title: title, subtitle: courseTitle),
        ),
      ]);
    }
    if (type == 'PDF' && lesson['contentFileRef'] != null) {
      return _MediaBox(icon: Icons.picture_as_pdf_outlined, text: 'A PDF document', action: 'Open PDF', onAction: () => _openPdf(context));
    }
    if (url != null && url.isNotEmpty) {
      return _MediaBox(icon: Icons.link, text: Uri.tryParse(url)?.host ?? url, action: 'Open resource', onAction: () => _openUrl(context, url));
    }
    return const SizedBox.shrink();
  }
}

class _MediaBox extends StatelessWidget {
  const _MediaBox({required this.icon, required this.text, this.action, this.onAction});

  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        color: AppColors.onSurface,
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 48, color: Colors.white),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 14)),
          if (action != null) ...[
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: AppColors.onSurface, minimumSize: const Size(0, 40)),
              onPressed: onAction,
              child: Text(action!),
            ),
          ],
        ]),
      ),
    );
  }
}

/// A video file in our own player, 16:9, tap to play or pause, with a seek bar. A file on our own server is fetched
/// with the sign-in. With [onProgress] it counts seconds really played (not skipped), saves them every 15 seconds and
/// reports completion once 90% has been played or the video ends, as the website does.
class NetworkVideoBox extends StatefulWidget {
  const NetworkVideoBox({super.key, required this.url, this.completed = false, this.onProgress, this.localFile});

  /// Absolute, or a path on the API server such as /api/liveclass/sessions/5/recording.
  final String url;

  /// A downloaded copy: played instead of [url], so it works without internet.
  final File? localFile;
  final bool completed;
  final VideoProgressSaver? onProgress;

  @override
  State<NetworkVideoBox> createState() => _NetworkVideoBoxState();
}

class _NetworkVideoBoxState extends State<NetworkVideoBox> {
  static const _completeAt = 0.9;

  late final VideoPlayerController _video;
  Timer? _tick;
  int _played = 0;
  int _sinceSave = 0;
  bool _completed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // A file on our own server needs the sign-in; anything else is fetched as is.
    final token = context.read<AuthService>().api.readAccessToken();
    final ours = widget.url.startsWith(apiBaseUrl) || widget.url.startsWith('/');
    final uri = Uri.parse(widget.url.startsWith('/') ? '$apiBaseUrl${widget.url}' : widget.url);
    final local = widget.localFile;
    _video = (local != null
        ? VideoPlayerController.file(local)
        : VideoPlayerController.networkUrl(uri, httpHeaders: ours && token != null ? {'Authorization': 'Bearer $token'} : const {}))
      ..initialize().then((_) {
        if (mounted) setState(() {});
      }, onError: (_) {
        if (mounted) setState(() => _error = 'Could not load the video.');
      });
    _video.addListener(_onVideo);
    _completed = widget.completed;
    if (widget.onProgress != null) _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onSecond());
  }

  void _onVideo() {
    final v = _video.value;
    if (v.isInitialized && !v.isPlaying && v.duration > Duration.zero && v.position >= v.duration - const Duration(milliseconds: 500)) {
      _report(finished: true);
    }
    if (mounted) setState(() {});
  }

  void _onSecond() {
    if (!_video.value.isPlaying) return;
    _played++;
    _sinceSave++;
    final total = _video.value.duration.inSeconds;
    if (!_completed && total > 0 && _played >= total * _completeAt) {
      _report(finished: true);
    } else if (_sinceSave >= 15) {
      _report();
    }
  }

  void _report({bool finished = false}) {
    final save = widget.onProgress;
    if (save == null || (finished && _completed)) return;
    _sinceSave = 0;
    if (finished) _completed = true;
    // Progress is saved again on the next beat; one failed save is not worth a message.
    save(
      watchedSeconds: _video.value.position.inSeconds,
      playedSeconds: _played,
      durationSeconds: _video.value.duration.inSeconds,
      completed: finished ? true : null,
    ).catchError((_) {});
  }

  @override
  void dispose() {
    _tick?.cancel();
    if (_played > 0 && _sinceSave > 0) _report();
    _video.removeListener(_onVideo);
    _video.dispose();
    super.dispose();
  }

  static String _clock(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return d.inHours > 0 ? '${d.inHours}:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final v = _video.value;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        color: Colors.black,
        child: _error != null
            ? Center(child: Text(_error!, style: const TextStyle(color: Colors.white)))
            : !v.isInitialized
                ? const Center(child: CircularProgressIndicator(color: Colors.white))
                : Stack(alignment: Alignment.center, children: [
                    Center(child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(_video))),
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => v.isPlaying ? _video.pause() : _video.play(),
                      ),
                    ),
                    if (!v.isPlaying)
                      IgnorePointer(
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: const BoxDecoration(color: Color(0xEBFFFFFF), shape: BoxShape.circle),
                          child: Icon(Icons.play_arrow, size: 36, color: AppColors.onSurface),
                        ),
                      ),
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 6,
                      child: Row(children: [
                        Text(_clock(v.position), style: const TextStyle(color: Colors.white, fontSize: 12)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: VideoProgressIndicator(
                            _video,
                            allowScrubbing: true,
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            colors: const VideoProgressColors(playedColor: Color(0xFFFF8A50), bufferedColor: Colors.white38, backgroundColor: Colors.white24),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(_clock(v.duration), style: const TextStyle(color: Colors.white, fontSize: 12)),
                      ]),
                    ),
                  ]),
      ),
    );
  }
}
