import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/secure_test.dart';
import '../core/theme.dart';

/// Sitting a test: one question at a time, a countdown, autosave, then the result.
/// Choice, true/false, short answer and coding (typed as text) are supported; secure tests never reach this screen.
class QuizAttemptScreen extends StatefulWidget {
  const QuizAttemptScreen({super.key, required this.paper});

  /// The AttemptViewResponse from starting or resuming an attempt.
  final Map<String, dynamic> paper;

  @override
  State<QuizAttemptScreen> createState() => _QuizAttemptScreenState();
}

class _QuizAttemptScreenState extends State<QuizAttemptScreen> with WidgetsBindingObserver {
  late final List<Map<String, dynamic>> _questions = (widget.paper['questions'] as List).cast<Map<String, dynamic>>();
  late final int _attemptId = (widget.paper['attemptId'] as num).toInt();
  final Map<int, Set<int>> _selected = {};
  final Map<int, TextEditingController> _text = {};
  final Stopwatch _clock = Stopwatch()..start();
  late final int _startSeconds = (widget.paper['secondsRemaining'] as num).toInt();
  Timer? _tick;
  Timer? _autosave;
  int _index = 0;

  /// Questions the student wants to look at again; only a reminder on this phone, not sent anywhere.
  final Set<int> _flagged = {};
  bool _submitting = false;
  Map<String, dynamic>? _result;

  int get _remaining => (_startSeconds - _clock.elapsed.inSeconds).clamp(0, 1 << 30);

  bool get _secure => widget.paper['secureMode'] == true && SecureTest.supported;
  final Map<int, int> _lastLength = {};
  late final Stopwatch _sinceEntered = Stopwatch()..start();
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    if (_secure) {
      WidgetsBinding.instance.addObserver(this);
      SecureTest.enter();
    }
    for (final q in _questions) {
      _text[(q['id'] as num).toInt()] = TextEditingController();
    }
    for (final a in (widget.paper['savedAnswers'] as List? ?? const []).cast<Map<String, dynamic>>()) {
      final id = (a['questionId'] as num).toInt();
      _selected[id] = ((a['selectedOptionIds'] as List?) ?? const []).map((e) => (e as num).toInt()).toSet();
      _text[id]?.text = a['answerText'] as String? ?? '';
    }
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_remaining == 0 && !_submitting && _result == null) {
        _submit(auto: true);
      } else {
        setState(() {});
      }
    });
    _autosave = Timer.periodic(const Duration(seconds: 30), (_) => _save());
  }

  /// The server decides whether a report counts and whether the attempt ends; the app only tells it what happened.
  Future<void> _report(String type, {String? detail}) async {
    if (_result != null || _submitting) return;
    final api = context.read<AuthService>().api.dio;
    try {
      final res = await api.post('/api/quiz-attempts/$_attemptId/violations', data: {
        'type': type,
        if (detail != null) 'detail': detail,
        'clientAt': DateTime.now().toUtc().toIso8601String(),
      });
      final out = res.data as Map<String, dynamic>;
      if (!mounted) return;
      if (out['terminated'] == true) {
        final result = await api.get('/api/quiz-attempts/$_attemptId/result');
        if (mounted) setState(() => _result = result.data as Map<String, dynamic>);
        await SecureTest.exit();
      } else if (out['counted'] == true) {
        await _warn(out['message'] as String? ?? 'Please do not leave the test.', out['warningsLeft']);
      }
    } catch (_) {
      // Best effort: a failed report must never interrupt the student's test.
    }
  }

  Future<void> _warn(String message, Object? warningsLeft) async {
    if (_dialogOpen || !mounted) return;
    _dialogOpen = true;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded, color: Colors.orange),
        title: const Text('Warning'),
        content: Text('$message${warningsLeft != null ? '\nWarnings left before the test ends: $warningsLeft' : ''}'),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('Back to the test'))],
      ),
    );
    _dialogOpen = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The pin confirmation and permission prompts also pause the app briefly: ignore the first seconds.
    if (!_secure || _sinceEntered.elapsed.inSeconds < 4 || _result != null) return;
    if (state == AppLifecycleState.paused) {
      _report('WINDOW_BLUR', detail: 'Left the app');
    } else if (state == AppLifecycleState.resumed) {
      SecureTest.isPinned().then((pinned) {
        if (!pinned) {
          _report('FULLSCREEN_EXIT', detail: 'Screen pinning was turned off');
          SecureTest.enter();
        }
      });
    }
  }

  /// A large jump in an answer box is a paste; the rules record it without counting it.
  void _typed(int id, String value) {
    final before = _lastLength[id] ?? 0;
    _lastLength[id] = value.length;
    if (_secure && value.length - before > 30) _report('PASTE_ATTEMPT', detail: 'Pasted ${value.length - before} characters');
    setState(() {});
  }

  @override
  void dispose() {
    if (_secure) {
      WidgetsBinding.instance.removeObserver(this);
      SecureTest.exit();
    }
    _tick?.cancel();
    _autosave?.cancel();
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>> _answers() {
    final out = <Map<String, dynamic>>[];
    for (final q in _questions) {
      final id = (q['id'] as num).toInt();
      final type = q['type'] as String;
      final text = _text[id]!.text;
      if (type == 'SHORT_ANSWER' || type == 'CODING') {
        if (text.trim().isEmpty) continue;
        out.add({'questionId': id, 'answerText': text, if (type == 'CODING' && q['codeLanguage'] != null) 'codeLanguage': q['codeLanguage']});
      } else {
        final sel = _selected[id];
        if (sel == null || sel.isEmpty) continue;
        out.add({'questionId': id, 'selectedOptionIds': sel.toList()});
      }
    }
    return out;
  }

  /// Best effort: a failed autosave must not interrupt the test, the final submit carries every answer anyway.
  Future<void> _save() async {
    if (_submitting || _result != null) return;
    try {
      await context.read<AuthService>().api.dio.put('/api/quiz-attempts/$_attemptId/answers', data: {'answers': _answers()});
    } catch (_) {}
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _submit({bool auto = false}) async {
    if (_submitting) return;
    final api = context.read<AuthService>().api.dio;
    final messenger = ScaffoldMessenger.of(context);
    if (!auto) {
      final answered = _answers().length;
      final ok = await _confirm('Submit test?', 'You answered $answered of ${_questions.length} questions. You cannot change answers after submitting.', 'Submit');
      if (!ok) return;
    }
    setState(() => _submitting = true);
    try {
      final res = await api.post('/api/quiz-attempts/$_attemptId/submit', data: {'answers': _answers()});
      if (mounted) setState(() => _result = res.data as Map<String, dynamic>);
      await SecureTest.exit();
    } catch (e) {
      if (mounted) {
        setState(() => _submitting = false);
        messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not submit. Try again.'))));
      }
    }
  }

  String _clockText() {
    final r = _remaining;
    final h = r ~/ 3600;
    final m = (r % 3600) ~/ 60;
    final s = r % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
  }

  bool _answered(int qid) => (_selected[qid]?.isNotEmpty ?? false) || (_text[qid]?.text.trim().isNotEmpty ?? false);

  void _goTo(int i) {
    if (i < 0 || i >= _questions.length) return;
    _save();
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    if (_result != null) return Scaffold(appBar: AppBar(title: const Text('Result')), body: QuizResultView(result: _result!));

    final q = _questions[_index];
    final id = (q['id'] as num).toInt();
    final type = q['type'] as String;
    final options = (q['options'] as List? ?? const []).cast<Map<String, dynamic>>();
    final low = _remaining < 300;
    final answeredCount = _questions.where((x) => _answered((x['id'] as num).toInt())).length;
    final last = _index == _questions.length - 1;
    final multi = type == 'MULTI_CHOICE';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final navigator = Navigator.of(context);
        final leave = await _confirm('Leave the test?', 'The timer keeps running and you can come back to resume until it ends.', 'Leave');
        if (leave && mounted) {
          await _save();
          navigator.pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(icon: const Icon(Icons.close), tooltip: 'Leave the test', onPressed: () => Navigator.maybePop(context)),
          title: Text(widget.paper['title'] as String? ?? 'Test', maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            Container(
              margin: const EdgeInsets.only(right: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: low ? const Color(0xFFFFDAD6) : AppColors.surfaceContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.timer_outlined, size: 16, color: low ? const Color(0xFF410002) : AppColors.onSurface),
                const SizedBox(width: 6),
                Text(_clockText(),
                    style: TextStyle(fontWeight: FontWeight.w500, fontFeatures: const [FontFeature.tabularFigures()], color: low ? const Color(0xFF410002) : AppColors.onSurface)),
              ]),
            ),
          ],
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Column(children: [
              Row(children: [
                Text('Question ${_index + 1} of ${_questions.length}', style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                const Spacer(),
                Text('$answeredCount answered', style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
              ]),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(value: (_index + 1) / _questions.length, minHeight: 4),
              ),
            ]),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              children: [
                Text('${q['marks']} ${q['marks'] == 1 ? 'mark' : 'marks'}${multi ? ' · choose all that apply' : ''}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.primary)),
                const SizedBox(height: 6),
                Text(q['questionText'] as String? ?? '', style: const TextStyle(fontSize: 18, height: 1.4, fontWeight: FontWeight.w500)),
                const SizedBox(height: 16),
                if (type == 'SHORT_ANSWER' || type == 'CODING') ...[
                  if (type == 'CODING' && q['codeLanguage'] != null)
                    Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Language: ${q['codeLanguage']}')),
                  TextField(
                    controller: _text[id],
                    minLines: type == 'CODING' ? 10 : 3,
                    maxLines: type == 'CODING' ? 20 : 6,
                    style: type == 'CODING' ? const TextStyle(fontFamily: 'monospace') : null,
                    autocorrect: type != 'CODING',
                    enableSuggestions: type != 'CODING',
                    decoration: InputDecoration(hintText: type == 'CODING' ? 'Write your code here' : 'Your answer', filled: true, fillColor: Colors.white),
                    contextMenuBuilder: _secure ? (context, state) => const SizedBox.shrink() : null,
                    onChanged: (v) => _typed(id, v),
                  ),
                ] else
                  for (final (oi, o) in options.indexed) ...[
                    _OptionCard(
                      letter: String.fromCharCode(65 + oi),
                      text: o['optionText'] as String? ?? '',
                      selected: _selected[id]?.contains((o['id'] as num).toInt()) ?? false,
                      onTap: () => setState(() {
                        final oid = (o['id'] as num).toInt();
                        if (multi) {
                          final set = _selected.putIfAbsent(id, () => {});
                          set.contains(oid) ? set.remove(oid) : set.add(oid);
                        } else {
                          _selected[id] = {oid};
                        }
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _flagged.contains(id) ? _flagged.remove(id) : _flagged.add(id)),
                    icon: Icon(_flagged.contains(id) ? Icons.flag : Icons.outlined_flag),
                    label: Text(_flagged.contains(id) ? 'Marked for review' : 'Mark for review'),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: _questions.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final qid = (_questions[i]['id'] as num).toInt();
                final current = i == _index;
                final done = _answered(qid);
                final flagged = _flagged.contains(qid);
                return Material(
                  color: current ? AppColors.primary : done ? AppColors.primaryContainer : Colors.transparent,
                  shape: CircleBorder(
                    side: current || done ? BorderSide.none : BorderSide(color: flagged ? AppColors.primary : AppColors.outline, width: flagged ? 2 : 1),
                  ),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => _goTo(i),
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: Center(
                        child: Text('${i + 1}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: current ? Colors.white : done ? AppColors.onPrimaryContainer : AppColors.onSurfaceVariant,
                            )),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ]),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.outlineVariant))),
            child: Row(children: [
              Expanded(child: OutlinedButton(onPressed: _index == 0 ? null : () => _goTo(_index - 1), child: const Text('Previous'))),
              const SizedBox(width: 12),
              Expanded(
                child: last
                    ? FilledButton(
                        onPressed: _submitting ? null : _submit,
                        child: _submitting
                            ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Text('Submit test'),
                      )
                    : FilledButton(onPressed: () => _goTo(_index + 1), child: const Text('Save and next')),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// One answer choice: a letter badge and the text, highlighted when chosen.
class _OptionCard extends StatelessWidget {
  const _OptionCard({required this.letter, required this.text, required this.selected, required this.onTap});

  final String letter;
  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFFFEDE5) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? AppColors.primary : AppColors.outlineVariant, width: selected ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: selected ? AppColors.primary : AppColors.surfaceContainer),
                child: Text(letter,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: selected ? Colors.white : AppColors.onSurfaceVariant)),
              ),
              const SizedBox(width: 14),
              Expanded(child: Text(text, style: const TextStyle(fontSize: 16))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// An attempt's outcome. Answers are shown only when the institute has released the result.
class QuizResultView extends StatelessWidget {
  const QuizResultView({super.key, required this.result});

  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final visible = result['resultVisible'] == true;
    final passed = result['passed'];
    final answers = (result['answers'] as List?)?.cast<Map<String, dynamic>>();
    final text = Theme.of(context).textTheme;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(result['quizTitle'] as String? ?? '', style: text.titleLarge),
        Text('Attempt ${result['attemptNo']} · ${result['status']}'),
        const SizedBox(height: 16),
        if (!visible)
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('Your answers are submitted. The result will be shown when your trainer releases it.')))
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text('${result['score'] ?? '-'} / ${result['totalMarks']}', style: text.headlineMedium?.copyWith(fontWeight: FontWeight.bold)),
                Text(result['percentage'] == null ? '' : '${(result['percentage'] as num).toStringAsFixed(1)}%'),
                const SizedBox(height: 8),
                if (passed != null)
                  Chip(
                    label: Text(passed == true ? 'Passed' : 'Not passed'),
                    backgroundColor: passed == true ? Colors.green.shade100 : Theme.of(context).colorScheme.errorContainer,
                  ),
                Text('Pass mark ${result['passPercentage']}%'),
              ]),
            ),
          ),
        if (result['terminatedReason'] != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Ended early: ${result['terminatedReason']}')),
        if (visible && answers != null) ...[
          const SizedBox(height: 16),
          Text('Review', style: text.titleMedium),
          for (final a in answers)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(a['correct'] == true ? Icons.check_circle : Icons.cancel, color: a['correct'] == true ? Colors.green : Theme.of(context).colorScheme.error, size: 18),
                    const SizedBox(width: 6),
                    Text('${a['marksAwarded']} / ${a['marks']}'),
                  ]),
                  const SizedBox(height: 6),
                  Text(a['questionText'] as String? ?? ''),
                  ..._detail(context, a),
                  if (a['explanation'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Explanation: ${a['explanation']}')),
                ]),
              ),
            ),
        ],
      ],
    );
  }

  List<Widget> _detail(BuildContext context, Map<String, dynamic> a) {
    final options = (a['options'] as List? ?? const []).cast<Map<String, dynamic>>();
    if (options.isNotEmpty) {
      final chosen = ((a['selectedOptionIds'] as List?) ?? const []).toSet();
      final right = ((a['correctOptionIds'] as List?) ?? const []).toSet();
      return [
        for (final o in options)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${right.contains(o['id']) ? '✓' : chosen.contains(o['id']) ? '✗' : '•'} ${o['optionText']}${chosen.contains(o['id']) ? '  (your answer)' : ''}',
              style: TextStyle(color: right.contains(o['id']) ? Colors.green.shade700 : null, fontWeight: chosen.contains(o['id']) ? FontWeight.bold : null),
            ),
          ),
      ];
    }
    return [
      if (a['answerText'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Your answer: ${a['answerText']}')),
      if (a['testsTotal'] != null) Text('Tests passed: ${a['testsPassed']} / ${a['testsTotal']}'),
    ];
  }
}
