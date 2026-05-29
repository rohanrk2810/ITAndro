import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';
import 'course_requests_screen.dart';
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

  /// Badge letters take turns in these inks, so neighbouring courses are easy to tell apart.
  static List<(Color, Color)> get _tints => <(Color, Color)>[
    (AppColors.surface, AppColors.primaryText),
    (AppColors.surface, AppColors.tertiary),
    (AppColors.surface, AppColors.isDark ? const Color(0xFFC4B5FD) : const Color(0xFF5B3BA8)),
    (AppColors.surface, AppColors.success),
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
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          NeuBox(
            depth: NeuDepth.pressed,
            radius: 26,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              Icon(Icons.search, color: AppColors.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(hintText: 'Search courses', border: InputBorder.none, isDense: true),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            ]),
          ),
          if (student) ...[
            const SizedBox(height: 16),
            Row(children: [
              for (final (f, label) in const [
                (_Filter.all, 'All'),
                (_Filter.inProgress, 'In progress'),
                (_Filter.completed, 'Completed')
              ]) ...[
                NeuBox(
                  depth: _filter == f ? NeuDepth.pressed : NeuDepth.raised,
                  radius: 18,
                  distance: 4,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  onTap: () => setState(() => _filter = f),
                  semanticLabel: label,
                  child: Text(label,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: _filter == f ? AppColors.primaryText : AppColors.onSurfaceVariant,
                      )),
                ),
                const SizedBox(width: 12),
              ],
              const Spacer(),
              NeuIconButton(
                icon: Icons.explore_outlined,
                tooltip: 'Browse all courses',
                size: 40,
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CourseCatalogScreen())),
              ),
            ]),
          ],
        ]),
      ),
      Expanded(
        child: AsyncBody<List<Map<String, dynamic>>>(
          load: () => _load(auth),
          isEmpty: (items) => items.isEmpty,
          emptyText: student ? 'You are not enrolled in a course yet. Tap the compass to browse courses and ask to join.' : 'No courses.',
          builder: (context, all, reload) {
            final items = all.where(_keep).toList();
            return RefreshIndicator(
              onRefresh: reload,
              child: items.isEmpty
                  ? ListView(children: const [
                      Padding(padding: EdgeInsets.all(32), child: Center(child: Text('No course matches.'))),
                    ])
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 18),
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
    return NeuBox(
      padding: const EdgeInsets.all(14),
      semanticLabel: c['title'] as String?,
      onTap: onOpen,
      child: Row(children: [
        NeuBox(
          depth: NeuDepth.pressed,
          radius: 14,
          distance: 4,
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: 56,
            height: 56,
            child: Center(child: Text(badge, style: TextStyle(color: tint.$2, fontSize: 18, fontWeight: FontWeight.w700))),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(c['title'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            Text(meta, style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
            if (pct != null) ...[
              const SizedBox(height: 10),
              NeuProgress(value: pct / 100, height: 8),
            ],
          ]),
        ),
        const SizedBox(width: 12),
        pct != null
            ? Text('${pct.round()}%',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.onSurfaceVariant))
            : Icon(Icons.chevron_right, color: AppColors.outline),
      ]),
    );
  }
}

/// One course: summary and progress, a Continue button, then every module with its lessons.
class CourseDetailScreen extends StatelessWidget {
  const CourseDetailScreen({super.key, required this.courseId, required this.title});

  final int courseId;
  final String title;

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthService>();
    final api = auth.api.dio;
    final student = auth.user!.role == 'STUDENT';
    return Scaffold(
      appBar: AppBar(title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: AsyncBody<Map<String, dynamic>>(
        load: () async => (await api.get('/api/courses/$courseId')).data as Map<String, dynamic>,
        builder: (context, d, reload) {
          final course = d['course'] as Map<String, dynamic>;
          final modules = ((d['modules'] as List?) ?? const []).cast<Map<String, dynamic>>();
          final progress = d['progress'] as Map<String, dynamic>?;
          final all = flattenLessons(d);
          // Continue = the first open lesson not yet done, else the first open lesson.
          final open = all.where((e) => e.lesson['accessible'] == true).toList();
          final next = open.where((e) => e.lesson['completed'] != true).firstOrNull ?? open.firstOrNull;

          Future<void> openLesson(Map<String, dynamic> l) async {
            if (l['accessible'] != true) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('This lesson is locked. Enrol in the course to open it.')));
              return;
            }
            await Navigator.of(context).push(MaterialPageRoute(
              builder: (_) =>
                  LessonScreen(courseTitle: course['title'] as String? ?? title, detail: d, lessonId: (l['id'] as num).toInt()),
            ));
            await reload();
          }

          final pct = ((progress?['progressPercent'] as num?) ?? 0).toDouble();
          return RefreshIndicator(
            onRefresh: reload,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 24),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (course['summary'] != null)
                      Text(course['summary'] as String,
                          style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.onSurfaceVariant)),
                    if (progress != null) ...[
                      const SizedBox(height: 16),
                      NeuProgress(value: pct / 100),
                      const SizedBox(height: 6),
                      Text('${progress['completedLessons']} of ${progress['totalLessons']} lessons done · ${pct.round()}%',
                          style: TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
                    ],
                    if (student && d['enrolled'] == false) ...[
                      const SizedBox(height: 20),
                      RequestToJoin(course: course),
                    ],
                    if (next != null) ...[
                      const SizedBox(height: 16),
                      SizedBox(
                        width: double.infinity,
                        child: NeuButton(
                          primary: true,
                          icon: Icons.play_arrow,
                          label: progress == null || pct == 0 ? 'Start learning' : 'Continue: ${next.lesson['title'] ?? ''}',
                          onPressed: () => openLesson(next.lesson),
                        ),
                      ),
                    ],
                  ]),
                ),
                if (modules.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('This course has no lessons yet.')),
                for (final (mi, m) in modules.indexed) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('MODULE ${mi + 1}',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: 0.5, color: AppColors.primaryText)),
                      Text(m['title'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    ]),
                  ),
                  for (final l in ((m['lessons'] as List?) ?? const []).cast<Map<String, dynamic>>())
                    ListTile(
                      minVerticalPadding: 10,
                      leading: Icon(
                        l['accessible'] != true
                            ? Icons.lock_outline
                            : l['completed'] == true
                                ? Icons.check_circle
                                : _lessonIcon(l['type'] as String?),
                        color: l['completed'] == true ? AppColors.success : AppColors.onSurfaceVariant,
                      ),
                      title: Text(l['title'] as String? ?? ''),
                      subtitle: l['durationMinutes'] == null ? null : Text('${l['durationMinutes']} min'),
                      onTap: () => openLesson(l),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  static IconData _lessonIcon(String? type) => switch (type) {
        'VIDEO' => Icons.play_circle_outline,
        'PDF' => Icons.picture_as_pdf_outlined,
        'LINK' => Icons.link,
        _ => Icons.article_outlined,
      };
}
