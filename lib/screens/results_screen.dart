import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

TextStyle get _muted => TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);

String _words(String? s) {
  if (s == null || s.isEmpty) return '';
  final w = s.replaceAll('_', ' ').toLowerCase();
  return w[0].toUpperCase() + w.substring(1);
}

/// Trainer: the tests of their batches; tap one for every student's result. Setting tests stays on the web app.
class ResultsScreen extends StatelessWidget {
  const ResultsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async => (await api.get('/api/quizzes', queryParameters: {'page': 0, 'size': 50})).data['content'] as List,
      isEmpty: (q) => q.isEmpty,
      emptyText: 'No tests yet. Tests are set from the website.',
      builder: (context, quizzes, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          itemCount: quizzes.length,
          separatorBuilder: (_, __) => const SizedBox(height: 18),
          itemBuilder: (context, i) {
            final q = quizzes[i] as Map<String, dynamic>;
            final status = q['status'] as String?;
            return NeuBox(
              padding: const EdgeInsets.all(16),
              semanticLabel: q['title'] as String?,
              onTap: status == 'DRAFT'
                  ? null
                  : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => QuizResultsScreen(quiz: q))),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    NeuLabel(_words(status), color: status == 'PUBLISHED' ? AppColors.success : AppColors.onSurfaceVariant),
                    const SizedBox(height: 6),
                    Text(q['title'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 4),
                    Text('${q['questionCount']} questions · ${q['totalMarks']} marks · pass ${q['passPercentage']}%', style: _muted),
                    if (status == 'DRAFT') Text('Not published yet', style: _muted),
                  ]),
                ),
                if (status != 'DRAFT') Icon(Icons.chevron_right, color: AppColors.outline),
              ]),
            );
          },
        ),
      ),
    );
  }
}

/// Every finished attempt at one test, best score first, with a summary on top.
class QuizResultsScreen extends StatelessWidget {
  const QuizResultsScreen({super.key, required this.quiz});

  final Map<String, dynamic> quiz;

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return Scaffold(
      appBar: AppBar(title: Text(quiz['title'] as String? ?? 'Results', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: AsyncBody<List<dynamic>>(
        load: () async => (await api.get('/api/quizzes/${quiz['id']}/results')).data as List,
        isEmpty: (r) => r.isEmpty,
        emptyText: 'No one has finished this test yet.',
        builder: (context, rows, reload) {
          final results = rows.cast<Map<String, dynamic>>();
          final scored = results.where((r) => r['percentage'] != null).toList();
          final avg = scored.isEmpty ? null : scored.fold<num>(0, (s, r) => s + (r['percentage'] as num)) / scored.length;
          final passed = results.where((r) => r['passed'] == true).length;
          final students = results.map((r) => r['studentId']).toSet().length;
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Row(children: [
                  _Stat(value: '$students', label: 'Students'),
                  const SizedBox(width: 14),
                  _Stat(value: avg == null ? '–' : '${avg.round()}%', label: 'Average'),
                  const SizedBox(width: 14),
                  _Stat(value: '$passed', label: 'Passed', color: AppColors.success),
                ]),
                const SizedBox(height: 22),
                for (final r in results) ...[
                  _ResultRow(result: r),
                  const SizedBox(height: 14),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, this.color});

  final String value;
  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: NeuBox(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 10),
        child: Column(children: [
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color ?? AppColors.onSurface)),
          const SizedBox(height: 2),
          Text(label, style: _muted),
        ]),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({required this.result});

  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final r = result;
    final pct = r['percentage'] as num?;
    final passed = r['passed'];
    final violations = (r['violationCount'] as num?) ?? 0;
    final answers = ((r['answers'] as List?) ?? const []).cast<Map<String, dynamic>>();
    return NeuBox(
      padding: const EdgeInsets.all(14),
      semanticLabel: r['studentName'] as String?,
      onTap: answers.isEmpty ? null : () => _showAnswers(context),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r['studentName'] as String? ?? 'Student', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
            const SizedBox(height: 3),
            Text(
              [
                'Attempt ${r['attemptNo']}',
                if (r['score'] != null) '${r['score']}/${r['totalMarks']}',
                if (r['submittedAt'] != null) timeAgo(r['submittedAt'] as String?),
                if (r['status'] != 'SUBMITTED') _words(r['status'] as String?),
              ].join(' · '),
              style: _muted,
            ),
            if (violations > 0 || r['terminatedReason'] != null)
              Text(
                [if (violations > 0) '$violations warnings', if (r['terminatedReason'] != null) '${r['terminatedReason']}'].join(' · '),
                style: TextStyle(fontSize: 12, color: AppColors.error),
              ),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(pct == null ? '–' : '$pct%',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: passed == true ? AppColors.success : passed == false ? AppColors.error : AppColors.onSurface)),
          if (passed != null) Text(passed == true ? 'Pass' : 'Fail', style: _muted),
        ]),
      ]),
    );
  }

  void _showAnswers(BuildContext context) {
    final answers = ((result['answers'] as List?) ?? const []).cast<Map<String, dynamic>>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.8,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            children: [
              Text('${result['studentName'] ?? 'Student'} · attempt ${result['attemptNo']}', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              for (final (i, a) in answers.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(a['correct'] == true ? Icons.check_circle : Icons.cancel, color: a['correct'] == true ? AppColors.success : AppColors.error),
                  title: Text('${i + 1}. ${a['questionText'] ?? ''}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  subtitle: a['answerText'] != null ? Text('${a['answerText']}', maxLines: 3, overflow: TextOverflow.ellipsis) : null,
                  trailing: Text('${a['marksAwarded']}/${a['marks']}'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
