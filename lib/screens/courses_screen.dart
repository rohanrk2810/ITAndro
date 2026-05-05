import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import 'lesson_screen.dart';

/// My courses: a student's enrolled courses with progress; staff see the course catalogue.
/// Search and the All / In progress / Completed chips filter the loaded list on the phone.
class CoursesScreen extends StatefulWidget {
  const CoursesScreen({super.key});

  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

enum _Filter { all, inProgress, completed }

class _CoursesScreenState extends State<CoursesScreen> {
  String _query = '';
  _Filter _filter = _Filter.all;

  static const _tints = <(Color, Color)>[
    (AppColors.primaryContainer, AppColors.onPrimaryContainer),
    (AppColors.tertiaryContainer, AppColors.onTertiaryContainer),
    (Color(0xFFE8DEF8), Color(0xFF21005D)),
    (Color(0xFFDDF3DD), Color(0xFF1B5E20)),
  ];

  /// One row per course: id, title, code, and for a student completedLessons, totalLessons, progressPercent.
  Future<List<Map<String, dynamic>>> _load(AuthService auth) async {
    final api = auth.api.dio;
    if (auth.user!.role != 'STUDENT') {
      final res = await api.get('/api/courses', queryParameters: {'page': 0, 'size': 50});
      return (res.data['content'] as List).cast<Map<String, dynamic>>();
    }
    final progress = ((await api.get('/api/progress/me')).data as List).cast<Map<String, dynamic>>();
    if (progress.isEmpty) return progress;
    // Names are a nicety: keep the "Course #id" fallback if the lookup fails.
    final info = await api.post('/api/courses/internal/lookup', data: progress.map((p) => p['courseId']).toSet().toList()).then(
          (r) => {for (final c in (r.data as List).cast<Map<String, dynamic>>()) c['id']: c},
          onError: (_) => <dynamic, Map<String, dynamic>>{},
        );
    return [
      for (final p in progress)
        {
          ...p,
          'id': p['courseId'],
          'title': info[p['courseId']]?['title'] ?? 'Course #${p['courseId']}',
          'code': info[p['courseId']]?['code'],
        }
    ];
  }

  bool _keep(Map<String, dynamic> c) {
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty && !'${c['title']} ${c['code'] ?? ''}'.toLowerCase().contains(q)) return false;
    final pct = c['progressPercent'] as num?;
    return switch (_filter) {
      _Filter.all => true,
      _Filter.inProgress => pct != null && pct < 100,
      _Filter.completed => pct != null && pct >= 100,
    };
  }

  static String _badge(Map<String, dynamic> c) {
    final code = (c['code'] as String? ?? '').replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    if (code.length >= 2) return code.substring(0, 2).toUpperCase();
    final words = '${c['title'] ?? ''}'.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    return (words.first[0] + (words.length > 1 ? words[1][0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthService>();
    final student = auth.user!.role == 'STUDENT';
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SearchBar(
            hintText: 'Search courses',
            leading: const Icon(Icons.search),
            elevation: const WidgetStatePropertyAll(0),
            backgroundColor: const WidgetStatePropertyAll(AppColors.surfaceContainer),
            onChanged: (v) => setState(() => _query = v),
          ),
          if (student) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final (f, label) in const [(_Filter.all, 'All'), (_Filter.inProgress, 'In progress'), (_Filter.completed, 'Completed')])
                FilterChip(
                  label: Text(label),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                  selectedColor: AppColors.primaryContainer,
                ),
            ]),
          ],
        ]),
      ),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          load: () => _load(auth),
          isEmpty: (items) => items.isEmpty,
          emptyText: student ? 'You are not enrolled in a course yet.' : 'No courses.',
          builder: (context, all, reload) {
            final items = all.where(_keep).toList();
            return RefreshIndicator(
              onRefresh: reload,
              child: items.isEmpty
                  ? ListView(children: const [
                      Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No course matches.'))),
                    ])
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, i) => _CourseCard(
                        course: items[i],
                        badge: _badge(items[i]),
                        tint: _tints[all.indexOf(items[i]) % _tints.length],
                        onOpen: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => CourseDetailScreen(
                              courseId: (items[i]['id'] as num).toInt(),
                              title: items[i]['title'] as String? ?? '',
                            ),
                          ));
                          await reload();
                        },
                      ),
                    ),
            );
          },
        ),
      ),
    ]);
  }
}

class _CourseCard extends StatelessWidget {
  const _CourseCard({required this.course, required this.badge, required this.tint, required this.onOpen});

  final Map<String, dynamic> course;
  final String badge;
  final (Color, Color) tint;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = course;
    final pct = c['progressPercent'] as num?;
    final hours = c['durationHours'];
    final meta = pct != null
        ? '${c['completedLessons'] ?? 0} of ${c['totalLessons'] ?? 0} lessons'
        : [c['code'], c['level'], if (hours != null) '$hours h'].where((e) => e != null).join(' · ');
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: tint.$1, borderRadius: BorderRadius.circular(12)),
              child: Text(badge, style: TextStyle(color: tint.$2, fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c['title'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                const SizedBox(height: 4),
                Text(meta, style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                if (pct != null) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: (pct / 100).clamp(0, 1).toDouble(), minHeight: 4),
                  ),
                ],
              ]),
            ),
            const SizedBox(width: 12),
            pct != null
                ? Text('${pct.round()}%', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.onSurfaceVariant))
                : const Icon(Icons.chevron_right, color: AppColors.outline),
          ]),
        ),
      ),
    );
  }
}

class CourseDetailScreen extends StatelessWidget {
  const CourseDetailScreen({super.key, required this.courseId, required this.title});

  final int courseId;
  final String title;

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: AsyncBody<Map<String, dynamic>>(
        load: () async => (await api.get('/api/courses/$courseId')).data as Map<String, dynamic>,
        builder: (context, d, reload) {
          final course = d['course'] as Map<String, dynamic>;
          final modules = (d['modules'] as List?) ?? const [];
          final progress = d['progress'] as Map<String, dynamic>?;
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (course['summary'] != null) Text(course['summary'] as String),
              if (progress != null) ...[
                const SizedBox(height: 12),
                LinearProgressIndicator(value: ((progress['progressPercent'] as num?) ?? 0) / 100),
                const SizedBox(height: 4),
                Text('${progress['completedLessons']} of ${progress['totalLessons']} lessons done'),
              ],
              const SizedBox(height: 12),
              for (final m in modules)
                ExpansionTile(
                  title: Text(m['title'] as String? ?? ''),
                  children: [
                    for (final l in (m['lessons'] as List? ?? const []))
                      ListTile(
                        dense: true,
                        leading: Icon(l['completed'] == true ? Icons.check_circle : Icons.circle_outlined),
                        title: Text(l['title'] as String? ?? ''),
                        subtitle: Text(l['type'] as String? ?? ''),
                        trailing: l['accessible'] == true ? const Icon(Icons.chevron_right, size: 18) : const Icon(Icons.lock_outline, size: 18),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(builder: (_) => LessonScreen(lesson: l as Map<String, dynamic>, enrolled: d['enrolled'] == true)),
                          );
                          await reload();
                        },
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
