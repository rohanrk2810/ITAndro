import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/theme.dart';
import '../widgets/neu.dart';
import 'quiz_result_view.dart';

/// Sits a test the administrator allowed on mobile: choice and short-answer questions only (the server refuses to
/// allow secure, camera and coding tests on a phone). Answers are saved as the student moves and every minute, so a
/// dropped connection or a closed app loses nothing; opening the test again resumes the same attempt.
class TestScreen extends StatefulWidget {
  const TestScreen({super.key, required this.quizId, required this.title});

  final int quizId;
  final String title;

  @override
  State<TestScreen> createState() => _TestScreenState();
}

class _TestScreenState extends State<TestScreen> with WidgetsBindingObserver {
  Dio get _api => context.read<AuthService>().api.dio;

  Map<String, dynamic>? _paper;
  Map<String, dynamic>? _result;
  String? _error;
  bool _busy = false;
  int _index = 0;
  int _secondsLeft = 0;
  Timer? _tick;
  int _sinceSave = 0;
  final Map<int, Set<int>> _picked = {};
  final Map<int, TextEditingController> _text = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _paper != null && _result == null) {
      _save();
    }
  }

  String _message(Object e) {
    if (e is DioException) {
      final data = e.response?.data;
      if (data is Map && data['message'] is String) return data['message'] as String;
    }
    return 'Could not reach the server. Check your connection and try again.';
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      final paper = (await _api.post('/api/quizzes/${widget.quizId}/attempts')).data as Map<String, dynamic>;
      for (final a in (paper['savedAnswers'] as List? ?? const [])) {
        final m = a as Map<String, dynamic>;
        final q = m['questionId'] as int;
        _picked[q] = ((m['selectedOptionIds'] as List?) ?? const []).cast<int>().toSet();
        if (m['answerText'] != null) _text[q] = TextEditingController(text: m['answerText'] as String);
      }
      setState(() {
        _paper = paper;
        _secondsLeft = paper['secondsRemaining'] as int;
        _busy = false;
      });
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    } catch (e) {
      setState(() {
        _error = _message(e);
        _busy = false;
      });
    }
  }

  void _onTick() {
    if (!mounted || _result != null) return;
    setState(() => _secondsLeft = _secondsLeft > 0 ? _secondsLeft - 1 : 0);
    if (_secondsLeft == 0) {
      _submit(auto: true);
      return;
    }
    if (++_sinceSave >= 60) _save();
  }

  List<Map<String, dynamic>> _answers() {
    final questions = (_paper!['questions'] as List).cast<Map<String, dynamic>>();
    return [
      for (final q in questions)
        {
          'questionId': q['id'],
          if (q['type'] == 'SHORT_ANSWER') 'answerText': _text[q['id']]?.text ?? '' else 'selectedOptionIds': (_picked[q['id']] ?? <int>{}).toList(),
        },
    ];
  }

  Future<void> _save() async {
    _sinceSave = 0;
    try {
      await _api.put('/api/quiz-attempts/${_paper!['attemptId']}/answers', data: {'answers': _answers()});
    } catch (_) {
      // The next save or the final submit sends everything again.
    }
  }

  Future<void> _submit({bool auto = false}) async {
    if (_busy || _result != null) return;
    if (!auto) {
      final answered = _answers().where((a) => (a['selectedOptionIds'] as List?)?.isNotEmpty == true || ((a['answerText'] as String?)?.trim().isNotEmpty ?? false)).length;
      final total = (_paper!['questions'] as List).length;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Submit the test?'),
          content: Text('You answered $answered of $total questions. You cannot change answers after submitting.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep going')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Submit')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _busy = true);
    try {
      final result = (await _api.post('/api/quiz-attempts/${_paper!['attemptId']}/submit', data: {'answers': _answers()})).data as Map<String, dynamic>;
      _tick?.cancel();
      setState(() {
        _result = result;
        _busy = false;
      });
    } catch (e) {
      setState(() => _busy = false);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_message(e))));
    }
  }

  String _clock(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

  Future<bool> _confirmLeave() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave the test?'),
        content: const Text('Your answers are saved and the clock keeps running. You can come back from the Tests list.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Stay')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Leave')),
        ],
      ),
    );
    if (ok == true) await _save();
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    if (_result != null) return _resultView();
    if (_paper == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: _error != null
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: 16),
                    NeuButton(label: 'Try again', onPressed: _start),
                  ]),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    final questions = (_paper!['questions'] as List).cast<Map<String, dynamic>>();
    final q = questions[_index];
    final id = q['id'] as int;
    final multi = q['type'] == 'MULTI_CHOICE';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _confirmLeave()) nav.pop();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title, overflow: TextOverflow.ellipsis),
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Text(_clock(_secondsLeft),
                    style: TextStyle(fontWeight: FontWeight.w600, color: _secondsLeft < 300 ? Colors.red : null)),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Question ${_index + 1} of ${questions.length} · ${q['marks']} marks', style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
            const SizedBox(height: 10),
            Text(q['questionText'] as String? ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
            const SizedBox(height: 16),
            if (q['type'] == 'SHORT_ANSWER')
              TextField(
                controller: _text.putIfAbsent(id, () => TextEditingController()),
                decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Your answer'),
                minLines: 1,
                maxLines: 4,
              )
            else
              for (final o in (q['options'] as List).cast<Map<String, dynamic>>())
                multi
                    ? CheckboxListTile(
                        value: (_picked[id] ?? {}).contains(o['id']),
                        title: Text(o['optionText'] as String),
                        onChanged: (v) => setState(() {
                          final set = _picked.putIfAbsent(id, () => <int>{});
                          v == true ? set.add(o['id'] as int) : set.remove(o['id'] as int);
                        }),
                      )
                    : RadioListTile<int>(
                        value: o['id'] as int,
                        groupValue: (_picked[id] ?? {}).isEmpty ? null : _picked[id]!.first,
                        title: Text(o['optionText'] as String),
                        onChanged: (v) => setState(() => _picked[id] = {v!}),
                      ),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(
                child: NeuButton(
                  label: 'Previous',
                  onPressed: _index == 0 ? null : () {
                    _save();
                    setState(() => _index--);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _index == questions.length - 1
                    ? NeuButton(label: 'Submit', primary: true, busy: _busy, onPressed: () => _submit())
                    : NeuButton(
                        label: 'Next',
                        onPressed: () {
                          _save();
                          setState(() => _index++);
                        },
                      ),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _resultView() {
    final r = _result!;
    return Scaffold(
      appBar: AppBar(title: const Text('Submitted')),
      body: r['resultVisible'] == true
          ? QuizResultView(result: r)
          : const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Your answers were received. Your result will show in My results once it is released.', textAlign: TextAlign.center),
              ),
            ),
    );
  }
}
