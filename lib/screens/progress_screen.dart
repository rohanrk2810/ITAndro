import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

Color _bandColor(String? band) => switch (band) {
      'GOOD' => const Color(0xFF2E7D32),
      'FAIR' => AppColors.primaryText,
      'LOW' => AppColors.error,
      _ => AppColors.onSurfaceVariant,
    };

const _heading = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
const _muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);

/// The signed-in student's own report: indicators, per-course progress, attendance and what to do next.
class ProgressScreen extends StatelessWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<Map<String, dynamic>>(
      load: () async => (await api.get('/api/reports/me/progress')).data as Map<String, dynamic>,
      builder: (context, r, reload) {
        final indicators = ((r['indicators'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final courses = ((r['courses'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final suggestions = ((r['suggestions'] as List?) ?? const []).cast<Map<String, dynamic>>();
        final att = r['attendance'] as Map<String, dynamic>?;
        final unavailable = (r['unavailable'] as List?) ?? const [];

        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              if (unavailable.isNotEmpty) ...[
                NeuBox(
                  depth: NeuDepth.pressed,
                  child: Text('Could not load just now: ${unavailable.join(', ')}. Pull down to retry.',
                      style: const TextStyle(fontSize: 13, color: AppColors.error)),
                ),
                const SizedBox(height: 20),
              ],
              if (indicators.isNotEmpty) ...[
                const Text('Overview', style: _heading),
                const SizedBox(height: 14),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 18,
                  crossAxisSpacing: 18,
                  childAspectRatio: 1.3,
                  padding: const EdgeInsets.all(4),
                  children: [
                    for (final i in indicators)
                      NeuBox(
                        padding: const EdgeInsets.all(14),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                          Text(i['percent'] == null ? '—' : '${(i['percent'] as num).round()}%',
                              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: _bandColor(i['band'] as String?))),
                          const SizedBox(height: 4),
                          Text(i['label'] as String? ?? '', maxLines: 2, overflow: TextOverflow.ellipsis, style: _muted),
                        ]),
                      ),
                  ],
                ),
              ],
              if (att != null) ...[
                const SizedBox(height: 24),
                const Text('Attendance', style: _heading),
                const SizedBox(height: 14),
                NeuBox(
                  padding: const EdgeInsets.all(18),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(att['percent'] == null ? 'No classes counted yet' : '${(att['percent'] as num).round()}% attended',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                    if (att['percent'] != null) ...[
                      const SizedBox(height: 12),
                      NeuProgress(value: ((att['percent'] as num) / 100).clamp(0, 1).toDouble()),
                    ],
                    const SizedBox(height: 12),
                    Text('Attended ${att['attended']} of ${att['counted']} · absent ${att['absent']} · excused ${att['excused']}', style: _muted),
                  ]),
                ),
              ],
              if (suggestions.isNotEmpty) ...[
                const SizedBox(height: 24),
                const Text('What to do next', style: _heading),
                for (final s in suggestions) ...[
                  const SizedBox(height: 14),
                  NeuBox(
                    padding: const EdgeInsets.all(14),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Icon(Icons.lightbulb_outline, color: AppColors.primaryText),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s['title'] as String? ?? '', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                          if (s['detail'] != null) ...[const SizedBox(height: 3), Text(s['detail'] as String, style: _muted)],
                        ]),
                      ),
                    ]),
                  ),
                ],
              ],
              if (courses.isNotEmpty) ...[
                const SizedBox(height: 24),
                const Text('Courses', style: _heading),
                for (final c in courses) ...[const SizedBox(height: 14), _CourseProgress(c)],
              ],
            ],
          ),
        );
      },
    );
  }
}

class _CourseProgress extends StatefulWidget {
  const _CourseProgress(this.c);

  final Map<String, dynamic> c;

  @override
  State<_CourseProgress> createState() => _CourseProgressState();
}

class _CourseProgressState extends State<_CourseProgress> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final pct = ((c['progressPercent'] as num?) ?? 0).toDouble();
    final modules = (c['modules'] as List? ?? const []).cast<Map<String, dynamic>>();
    return NeuBox(
      padding: const EdgeInsets.all(16),
      semanticLabel: c['courseTitle'] as String?,
      onTap: modules.isEmpty ? null : () => setState(() => _open = !_open),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(c['courseTitle'] as String? ?? 'Course #${c['courseId']}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
          ),
          Text('${pct.round()}%', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.primaryText)),
          if (modules.isNotEmpty) Icon(_open ? Icons.expand_less : Icons.expand_more, color: AppColors.onSurfaceVariant),
        ]),
        const SizedBox(height: 10),
        NeuProgress(value: (pct / 100).clamp(0, 1)),
        const SizedBox(height: 8),
        Text('${c['completedLessons']} of ${c['totalLessons']} lessons', style: _muted),
        if (_open)
          for (final m in modules)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Expanded(child: Text(m['title'] as String? ?? '', style: const TextStyle(fontSize: 14))),
                Text('${m['completed']}/${m['lessons']}', style: _muted),
              ]),
            ),
      ]),
    );
  }
}
