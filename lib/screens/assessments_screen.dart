import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../core/secure_test.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';
import 'quiz_attempt_screen.dart';

/// Students: tests and assignments. Setting and marking work stays on the web app.
class AssessmentsScreen extends StatelessWidget {
  const AssessmentsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.read<AuthService>().user!.role != 'STUDENT') {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Creating, publishing and marking tests and assignments is available on the web app.', textAlign: TextAlign.center),
        ),
      );
    }
    return const _TestsAndAssignments();
  }
}

class _TestsAndAssignments extends StatefulWidget {
  const _TestsAndAssignments();

  @override
  State<_TestsAndAssignments> createState() => _TestsAndAssignmentsState();
}

class _TestsAndAssignmentsState extends State<_TestsAndAssignments> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: NeuBox(
          depth: NeuDepth.pressed,
          radius: 24,
          padding: const EdgeInsets.all(4),
          child: Row(children: [
            for (final (i, label) in const [(0, 'Tests'), (1, 'Assignments')])
              Expanded(
                child: NeuBox(
                  depth: _tab == i ? NeuDepth.raised : NeuDepth.flat,
                  radius: 20,
                  distance: 3,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  semanticLabel: label,
                  onTap: () => setState(() => _tab = i),
                  child: Center(
                    child: Text(label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: _tab == i ? AppColors.primaryText : AppColors.onSurfaceVariant,
                        )),
                  ),
                ),
              ),
          ]),
        ),
      ),
      Expanded(child: IndexedStack(index: _tab, children: const [_TestsTab(), _AssignmentsTab()])),
    ]);
  }
}

class _TestsTab extends StatefulWidget {
  const _TestsTab();

  @override
  State<_TestsTab> createState() => _TestsTabState();
}

class _TestsTabState extends State<_TestsTab> {
  Key _refresh = UniqueKey();

  /// Camera and microphone checks need the desktop app. A secure test without them can be taken on Android.
  bool _needsDesktop(Map<String, dynamic> t) =>
      t['requireCamera'] == true || t['requireMicrophone'] == true || (t['secureMode'] == true && !SecureTest.supported);

  Future<bool> _acceptRules(Map<String, dynamic> t) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Secure test'),
        content: Text(
          'While you take this test:\n'
          '• The app is pinned to the screen. Android will ask you to confirm.\n'
          '• Screenshots and screen recording are blocked.\n'
          '• Leaving the app is recorded as a violation. After ${t['maxViolations']} violations the test ends.\n'
          '• Copying and pasting is recorded.\n\n'
          'Close other apps and turn on Do Not Disturb before you start.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('I understand, start')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _start(Map<String, dynamic> t) async {
    final api = context.read<AuthService>().api.dio;
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final resuming = t['inProgressAttemptId'] != null;
    // Starting uses up an attempt, so the rules are accepted before the request, not after.
    if (t['secureMode'] == true && !await _acceptRules(t)) return;
    try {
      final res = resuming
          ? await api.get('/api/quiz-attempts/${t['inProgressAttemptId']}')
          : await api.post('/api/quizzes/${t['id']}/attempts');
      await navigator.push(MaterialPageRoute(builder: (_) => QuizAttemptScreen(paper: res.data as Map<String, dynamic>)));
      if (mounted) setState(() => _refresh = UniqueKey());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not start the test.'))));
    }
  }

  Future<void> _results(Map<String, dynamic> t) async {
    final api = context.read<AuthService>().api.dio;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(t['title'] as String? ?? 'Results')),
        body: AsyncBody<List<dynamic>>(
          load: () async => (await api.get('/api/quizzes/${t['id']}/attempts/mine')).data as List,
          isEmpty: (a) => a.isEmpty,
          emptyText: 'No attempts yet.',
          builder: (context, attempts, _) => ListView(
            children: [
              for (final a in attempts.cast<Map<String, dynamic>>())
                ListTile(
                  title: Text('Attempt ${a['attemptNo']} · ${a['status']}'),
                  subtitle: Text(a['resultVisible'] == true && a['percentage'] != null ? '${(a['percentage'] as num).toStringAsFixed(1)}% · ${a['passed'] == true ? 'Passed' : 'Not passed'}' : 'Result not released'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () async {
                    final nav = Navigator.of(context);
                    final full = (await api.get('/api/quiz-attempts/${a['attemptId']}/result')).data as Map<String, dynamic>;
                    await nav.push(MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Result')), body: QuizResultView(result: full))));
                  },
                ),
            ],
          ),
        ),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      key: _refresh,
      load: () async => (await api.get('/api/quizzes/available')).data as List,
      isEmpty: (t) => t.isEmpty,
      emptyText: 'No tests right now.',
      builder: (context, tests, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          itemCount: tests.length,
          separatorBuilder: (_, __) => const SizedBox(height: 20),
          itemBuilder: (context, i) {
            final t = tests[i] as Map<String, dynamic>;
            final desktopOnly = _needsDesktop(t);
            final resuming = t['inProgressAttemptId'] != null;
            final canStart = resuming || t['canStart'] == true;
            final used = t['attemptsUsed'] as num? ?? 0;
            final open = t['openNow'] == true;
            final best = t['bestPercentage'] as num?;
            return NeuBox(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  NeuLabel(
                    desktopOnly ? 'Desktop app only' : resuming ? 'In progress' : open ? 'Open now' : 'Not open',
                    color: desktopOnly ? AppColors.error : open || resuming ? const Color(0xFF2E7D32) : AppColors.onSurfaceVariant,
                  ),
                  if (t['secureMode'] == true) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.lock_outline, size: 14, color: AppColors.onSurfaceVariant),
                    const SizedBox(width: 2),
                    const Text('Secure', style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                  ],
                ]),
                const SizedBox(height: 8),
                Text(t['title'] as String? ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                const SizedBox(height: 6),
                Text('${t['durationMinutes']} min · ${t['totalMarks']} marks · pass ${t['passPercentage']}% · attempts $used/${t['attemptsAllowed']}',
                    style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                if (t['availableUntil'] != null)
                  Text('Open until ${(t['availableUntil'] as String).replaceFirst('T', ' ').split('.').first}',
                      style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                if (best != null) ...[
                  const SizedBox(height: 6),
                  Text('Best ${best.toStringAsFixed(1)}%${t['passed'] == true ? ' · Passed' : ''}',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: t['passed'] == true ? const Color(0xFF2E7D32) : AppColors.onSurface)),
                ],
                if (desktopOnly)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('This test needs the camera check of the secure desktop app.', style: TextStyle(fontSize: 13, color: AppColors.error)),
                  ),
                const SizedBox(height: 16),
                Row(children: [
                  if (used > 0 || resuming) ...[
                    Expanded(child: NeuButton(label: 'Results', onPressed: () => _results(t))),
                    const SizedBox(width: 14),
                  ],
                  Expanded(
                    child: NeuButton(
                      primary: true,
                      label: resuming ? 'Resume' : 'Start',
                      onPressed: desktopOnly || !canStart ? null : () => _start(t),
                    ),
                  ),
                ]),
              ]),
            );
          },
        ),
      ),
    );
  }
}

class _AssignmentsTab extends StatelessWidget {
  const _AssignmentsTab();

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async => (await api.get('/api/assignments/mine')).data as List,
      isEmpty: (a) => a.isEmpty,
      emptyText: 'No assignments.',
      builder: (context, items, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 18),
          itemBuilder: (context, i) {
            final a = items[i] as Map<String, dynamic>;
            final mine = a['mySubmission'] as Map<String, dynamic>?;
            final (label, color) = _submissionState(a, mine);
            return NeuBox(
              padding: const EdgeInsets.all(16),
              semanticLabel: a['title'] as String?,
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => AssignmentScreen(assignmentId: (a['id'] as num).toInt())));
                await reload();
              },
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    NeuLabel(label, color: color),
                    const SizedBox(height: 6),
                    Text(a['title'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 4),
                    Text('Due ${_due(a['dueAt'] as String?)} · ${a['maxMarks']} marks',
                        style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: AppColors.outline),
              ]),
            );
          },
        ),
      ),
    );
  }
}

String _due(String? iso) {
  final t = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (t == null) return iso ?? '';
  final hh = t.hour.toString().padLeft(2, '0');
  final mm = t.minute.toString().padLeft(2, '0');
  return '${dayLabel('${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}')}, ${clock12('$hh:$mm')}';
}

(String, Color) _submissionState(Map<String, dynamic> a, Map<String, dynamic>? mine) {
  if (mine == null) return a['overdue'] == true ? ('Overdue', AppColors.error) : ('To do', AppColors.primaryText);
  return switch (mine['status']) {
    'EVALUATED' => ('Marked', const Color(0xFF2E7D32)),
    'LATE' => ('Submitted late', AppColors.primaryText),
    _ => ('Submitted', const Color(0xFF2E7D32)),
  };
}

class AssignmentScreen extends StatefulWidget {
  const AssignmentScreen({super.key, required this.assignmentId});

  final int assignmentId;

  @override
  State<AssignmentScreen> createState() => _AssignmentScreenState();
}

class _AssignmentScreenState extends State<AssignmentScreen> {
  final _answer = TextEditingController();
  final List<Map<String, dynamic>> _files = [];
  bool _busy = false;
  bool _uploading = false;
  bool _filled = false;
  Key _refresh = UniqueKey();

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Dio get _api => context.read<AuthService>().api.dio;

  Future<void> _download(String ref, String name) async {
    final messenger = ScaffoldMessenger.of(context);
    final problem = await downloadAndOpen(_api, '/api/files/$ref/download', name);
    if (problem != null) messenger.showSnackBar(SnackBar(content: Text(problem)));
  }

  Future<void> _attach() async {
    final api = _api;
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (picked == null) return;
    setState(() => _uploading = true);
    try {
      for (final f in picked.files) {
        if (f.path == null) continue;
        final res = await api.post('/api/files',
            queryParameters: {'category': 'SUBMISSION'},
            data: FormData.fromMap({'file': await MultipartFile.fromFile(f.path!, filename: f.name)}));
        final up = res.data as Map<String, dynamic>;
        if (!mounted) return;
        setState(() => _files.add({
              'fileRef': '${up['id']}',
              'fileName': up['filename'] ?? f.name,
              'contentType': up['contentType'],
              'sizeBytes': up['sizeBytes'],
            }));
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not upload the file.'))));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _submit() async {
    if (_answer.text.trim().isEmpty && _files.isEmpty) return;
    final api = _api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await api.post('/api/assignments/${widget.assignmentId}/submissions', data: {
        if (_answer.text.trim().isNotEmpty) 'textAnswer': _answer.text,
        'files': _files,
      });
      messenger.showSnackBar(const SnackBar(content: Text('Submitted.')));
      if (mounted) {
        setState(() {
          _files.clear();
          _refresh = UniqueKey();
        });
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not submit.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _fileRow(String name, {VoidCallback? onTap, VoidCallback? onRemove}) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: NeuBox(
          depth: NeuDepth.pressed,
          radius: 14,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          onTap: onTap,
          semanticLabel: name,
          child: Row(children: [
            const Icon(Icons.description_outlined, size: 20, color: AppColors.primaryText),
            const SizedBox(width: 10),
            Expanded(child: Text(name, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14))),
            if (onTap != null) const Icon(Icons.download_outlined, size: 20, color: AppColors.onSurfaceVariant),
            if (onRemove != null)
              IconButton(
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 20),
                onPressed: onRemove,
              ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final api = _api;
    const muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: const Text('Assignment')),
      body: AsyncBody<Map<String, dynamic>>(
        key: _refresh,
        load: () async => (await api.get('/api/assignments/${widget.assignmentId}')).data as Map<String, dynamic>,
        builder: (context, a, _) {
          final mine = a['mySubmission'] as Map<String, dynamic>?;
          final evaluated = mine != null && (mine['status'] == 'EVALUATED');
          final closed = a['overdue'] == true && a['allowLate'] != true;
          final (label, color) = _submissionState(a, mine);
          final submitted = (mine?['files'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
          if (!_filled && mine?['textAnswer'] != null) {
            _answer.text = mine!['textAnswer'] as String;
            _filled = true;
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              NeuBox(
                padding: const EdgeInsets.all(18),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  NeuLabel(label, color: color),
                  const SizedBox(height: 8),
                  Text(a['title'] as String? ?? '', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 6),
                  Text('Due ${_due(a['dueAt'] as String?)} · ${a['maxMarks']} marks', style: muted),
                  if (a['instructions'] != null) ...[
                    const SizedBox(height: 14),
                    SelectableText(a['instructions'] as String, style: const TextStyle(fontSize: 15, height: 1.45)),
                  ],
                  if (a['attachmentRef'] != null)
                    _fileRow(a['attachmentName'] as String? ?? 'Attached file',
                        onTap: () => _download('${a['attachmentRef']}', a['attachmentName'] as String? ?? 'assignment-file')),
                ]),
              ),
              if (mine != null) ...[
                const SizedBox(height: 20),
                NeuBox(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Your submission', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    if (mine['marks'] != null) ...[
                      const SizedBox(height: 8),
                      Text('${mine['marks']} / ${a['maxMarks']} marks',
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.primaryText)),
                    ],
                    if (mine['feedback'] != null) ...[
                      const SizedBox(height: 8),
                      Text('Feedback: ${mine['feedback']}', style: const TextStyle(fontSize: 14)),
                    ],
                    for (final f in submitted)
                      _fileRow('${f['fileName'] ?? f['fileRef']}',
                          onTap: () => _download('${f['fileRef']}', '${f['fileName'] ?? f['fileRef']}')),
                  ]),
                ),
              ],
              const SizedBox(height: 20),
              if (evaluated)
                const Text('This has been marked.', style: muted)
              else if (closed)
                const Text('The deadline has passed and late work is not accepted.', style: TextStyle(fontSize: 13, color: AppColors.error))
              else ...[
                NeuBox(
                  depth: NeuDepth.pressed,
                  radius: 16,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                  child: TextField(
                    controller: _answer,
                    minLines: 5,
                    maxLines: 12,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      hintText: 'Write your answer',
                    ),
                  ),
                ),
                for (final (i, f) in _files.indexed)
                  _fileRow('${f['fileName']}', onRemove: () => setState(() => _files.removeAt(i))),
                const SizedBox(height: 18),
                Row(children: [
                  Expanded(
                    child: NeuButton(
                      label: 'Attach file',
                      icon: Icons.attach_file,
                      busy: _uploading,
                      onPressed: _uploading || _busy ? null : _attach,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: NeuButton(
                      primary: true,
                      label: mine == null ? 'Submit' : 'Submit again',
                      busy: _busy,
                      onPressed: _busy || _uploading ? null : _submit,
                    ),
                  ),
                ]),
              ],
            ],
          );
        },
      ),
    );
  }
}
