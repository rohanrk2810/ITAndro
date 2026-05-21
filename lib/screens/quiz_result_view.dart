import 'package:flutter/material.dart';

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
