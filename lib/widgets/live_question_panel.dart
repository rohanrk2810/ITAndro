import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/theme.dart';
import 'neu.dart';

/// The question the trainer is asking right now, over the bottom of the class, as on the website. Checked every
/// five seconds and at once when the room says a question was asked or closed ([trigger]).
class LiveQuestionPanel extends StatefulWidget {
  const LiveQuestionPanel({super.key, required this.api, required this.classSessionId, required this.trigger});

  final Dio api;
  final int classSessionId;

  /// Fired by the room on its 'live-question' and 'live-question-closed' messages.
  final Listenable trigger;

  @override
  State<LiveQuestionPanel> createState() => _LiveQuestionPanelState();
}

class _LiveQuestionPanelState extends State<LiveQuestionPanel> {
  Map<String, dynamic>? _question;
  int? _hidden;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
    widget.trigger.addListener(_refresh);
  }

  @override
  void dispose() {
    _timer?.cancel();
    widget.trigger.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final res = await widget.api.get('/api/liveclass/class-sessions/${widget.classSessionId}/questions/open');
      final q = res.statusCode == 204 || res.data is! Map ? null : res.data as Map<String, dynamic>;
      if (!mounted) return;
      // Keep the open form (and what the student has typed) while it is the same question.
      if (q?['id'] != _question?['id'] || q == null) setState(() => _question = q);
    } catch (_) {
      // The next check tries again.
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _question;
    if (q == null || q['status'] != 'OPEN' || q['myAnswer'] != null || _hidden == q['id']) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7, maxWidth: 640),
          child: Material(
            color: AppColors.surface,
            elevation: 8,
            borderRadius: BorderRadius.circular(18),
            child: _AnswerForm(
              key: ValueKey(q['id']),
              api: widget.api,
              question: q,
              onHide: () => setState(() => _hidden = q['id'] as int?),
              onAnswered: (answered) => setState(() => _question = answered),
            ),
          ),
        ),
      ),
    );
  }
}

class _AnswerForm extends StatefulWidget {
  const _AnswerForm({super.key, required this.api, required this.question, required this.onHide, required this.onAnswered});

  final Dio api;
  final Map<String, dynamic> question;
  final VoidCallback onHide;
  final ValueChanged<Map<String, dynamic>> onAnswered;

  @override
  State<_AnswerForm> createState() => _AnswerFormState();
}

class _AnswerFormState extends State<_AnswerForm> {
  final Set<int> _selected = {};
  late final _text = TextEditingController();
  late final _code = TextEditingController(text: widget.question['starterCode'] as String? ?? '');
  bool _busy = false;
  List<dynamic>? _bigDataset;

  Map<String, dynamic> get q => widget.question;
  String get _type => q['type'] as String? ?? 'OTHER';
  bool get _choice => _type == 'MCQ' || _type == 'MULTIPLE_SELECT' || _type == 'TRUE_FALSE';

  @override
  void initState() {
    super.initState();
    // A database too big to travel with the question is fetched on its own.
    if (q['datasetLarge'] == true) {
      widget.api.get('/api/liveclass/questions/${q['id']}/dataset').then((r) {
        if (mounted) setState(() => _bigDataset = r.data as List<dynamic>?);
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _code.dispose();
    super.dispose();
  }

  void _toggle(int i) => setState(() {
        if (_type == 'MULTIPLE_SELECT') {
          _selected.contains(i) ? _selected.remove(i) : _selected.add(i);
        } else {
          _selected
            ..clear()
            ..add(i);
        }
      });

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    final Map<String, dynamic> body;
    if (_choice) {
      if (_selected.isEmpty) return _say(messenger, 'Pick an answer.');
      body = {'selected': _selected.toList()..sort()};
    } else if (_type == 'CODING') {
      if (_code.text.trim().isEmpty) return _say(messenger, 'Write your code first.');
      body = {'code': _code.text, if (q['language'] != null) 'language': q['language']};
    } else {
      if (_text.text.trim().isEmpty) return _say(messenger, 'Write your answer.');
      body = {'text': _text.text};
    }
    setState(() => _busy = true);
    try {
      final res = await widget.api.post('/api/liveclass/questions/${q['id']}/answer', data: body);
      final answered = res.data as Map<String, dynamic>;
      final mine = answered['myAnswer'] as Map<String, dynamic>?;
      final correct = mine?['correct'];
      _say(
        messenger,
        correct == null
            ? 'Answer submitted. The trainer will review it.'
            : correct == true
                ? 'Correct! +${mine?['awardedMarks'] ?? 0} marks'
                : 'Not quite right.',
      );
      widget.onAnswered(answered);
    } catch (e) {
      _say(messenger, apiErrorMessage(e, 'Could not submit your answer.'));
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(ScaffoldMessengerState m, String text) => m.showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final options = ((q['options'] as List?) ?? const []).cast<String>();
    final tables = (q['dataset'] as List?) ?? _bigDataset ?? const [];
    final mono = TextStyle(fontFamily: 'monospace', fontSize: 13, color: AppColors.onSurface);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          NeuLabel('Question · ${q['marks'] ?? 0} marks', color: AppColors.primaryText),
          const Spacer(),
          TextButton(onPressed: widget.onHide, child: const Text('Hide')),
        ]),
        Text(q['prompt'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        if (q['snippet'] != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.surfaceContainer, borderRadius: BorderRadius.circular(10)),
            child: SingleChildScrollView(
                scrollDirection: Axis.horizontal, child: SelectableText(q['snippet'] as String, style: mono)),
          ),
        ],
        for (final t in tables.cast<Map<String, dynamic>>()) ...[
          const SizedBox(height: 10),
          Text('${t['name']}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onSurfaceVariant)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 32,
              dataRowMinHeight: 28,
              dataRowMaxHeight: 36,
              columns: [for (final c in (t['columns'] as List)) DataColumn(label: Text('$c', style: mono))],
              rows: [
                for (final r in (t['rows'] as List))
                  DataRow(cells: [for (final v in (r as List)) DataCell(Text('$v', style: mono))]),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (_choice)
          for (final (i, o) in (_type == 'TRUE_FALSE' && options.isEmpty ? const ['True', 'False'] : options).indexed) ...[
            NeuBox(
              depth: _selected.contains(i) ? NeuDepth.pressed : NeuDepth.raised,
              radius: 14,
              distance: 4,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              semanticLabel: o,
              onTap: () => _toggle(i),
              child: Row(children: [
                Icon(
                  _type == 'MULTIPLE_SELECT'
                      ? (_selected.contains(i) ? Icons.check_box : Icons.check_box_outline_blank)
                      : (_selected.contains(i) ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                  color: _selected.contains(i) ? AppColors.primaryText : AppColors.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(o, style: const TextStyle(fontSize: 15))),
              ]),
            ),
            const SizedBox(height: 10),
          ]
        else
          NeuBox(
            depth: NeuDepth.pressed,
            radius: 14,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: TextField(
              controller: _type == 'CODING' ? _code : _text,
              minLines: _type == 'CODING' ? 6 : 2,
              maxLines: _type == 'CODING' ? 14 : 5,
              style: _type == 'CODING' ? mono : null,
              decoration: InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: _type == 'CODING' ? 'Write your code' : 'Your answer',
              ),
            ),
          ),
        const SizedBox(height: 8),
        NeuButton(primary: true, label: 'Submit answer', busy: _busy, onPressed: _busy ? null : _submit),
      ],
    );
  }
}
