import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';
import 'announcements_screen.dart';
import 'courses_screen.dart';
import 'finance_screen.dart';
import 'home_screen.dart';
import 'live_classes_screen.dart';
import 'notifications_screen.dart';
import 'progress_screen.dart';

/// Home tab. Student: next live class, course to continue, attendance, tests, fees and announcements.
/// Everyone else: the institute summary, if their role may see it.
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key, required this.onOpenTab});

  /// Switches the bottom bar to another tab ([HomeTab]).
  final void Function(int tab) onOpenTab;

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthService>();
    return Column(children: [
      _Greeting(name: auth.user!.fullName),
      Expanded(
        child: auth.user!.role == 'STUDENT' ? _StudentDashboard(auth: auth, onOpenTab: onOpenTab) : _StaffDashboard(auth: auth, onOpenTab: onOpenTab),
      ),
    ]);
  }
}

class _Greeting extends StatelessWidget {
  const _Greeting({required this.name});

  final String name;

  String get _hello {
    final h = DateTime.now().hour;
    return h < 12 ? 'Good morning' : h < 17 ? 'Good afternoon' : 'Good evening';
  }

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 12),
      child: Row(children: [
        NeuBox(
          radius: 24,
          distance: 4,
          padding: EdgeInsets.zero,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(child: Text(_initials, style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.primaryText))),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_hello, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
          ]),
        ),
        const NeuBox(radius: 24, distance: 4, padding: EdgeInsets.zero, child: NotificationBell()),
        const SizedBox(width: 8),
      ]),
    );
  }
}

/// Everything the student home shows. Each part loads on its own, so one failing call hides only its card.
class _StudentHome {
  Map<String, dynamic>? nextClass;
  Map<String, dynamic>? continueCourse;
  num? attendancePercent;
  int? testsDue;
  num? feesDue;
  List<Map<String, dynamic>> news = const [];
}

class _StudentDashboard extends StatelessWidget {
  const _StudentDashboard({required this.auth, required this.onOpenTab});

  final AuthService auth;
  final void Function(int tab) onOpenTab;

  Future<_StudentHome> _load() async {
    final api = auth.api.dio;
    final home = _StudentHome();
    Future<void> part(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {
        // Leave this part empty; the rest of the home still shows.
      }
    }

    await Future.wait([
      part(() async {
        final list = ((await api.get('/api/liveclass/upcoming')).data as List).cast<Map<String, dynamic>>();
        if (list.isNotEmpty) home.nextClass = list.firstWhere((s) => s['status'] == 'LIVE', orElse: () => list.first);
      }),
      part(() async {
        final progress = ((await api.get('/api/progress/me')).data as List).cast<Map<String, dynamic>>();
        final open = progress.where((p) => ((p['progressPercent'] as num?) ?? 0) < 100).toList()
          ..sort((a, b) => ((b['progressPercent'] as num?) ?? 0).compareTo((a['progressPercent'] as num?) ?? 0));
        final pick = open.isNotEmpty ? open.first : (progress.isNotEmpty ? progress.first : null);
        if (pick != null) {
          final names = await api
              .post('/api/courses/internal/lookup', data: [pick['courseId']])
              .then((r) => {for (final c in r.data as List) c['id']: c['title']}, onError: (_) => <dynamic, dynamic>{});
          pick['courseTitle'] = names[pick['courseId']];
          home.continueCourse = pick;
        }
      }),
      part(() async {
        final r = (await api.get('/api/reports/me/progress')).data as Map<String, dynamic>;
        home.attendancePercent = (r['attendance'] as Map<String, dynamic>?)?['percent'] as num?;
      }),
      part(() async {
        final tests = ((await api.get('/api/quizzes/available')).data as List).cast<Map<String, dynamic>>();
        home.testsDue = tests.where((t) => t['openNow'] == true && (t['canStart'] == true || t['inProgressAttemptId'] != null)).length;
      }),
      part(() async {
        final plans = ((await api.get('/api/fees/me')).data as List).cast<Map<String, dynamic>>();
        home.feesDue = plans.fold<num>(0, (sum, p) => sum + ((p['outstanding'] as num?) ?? 0));
      }),
      part(() async {
        final res = await api.get('/api/announcements', queryParameters: {'page': 0, 'size': 5});
        home.news = (res.data['content'] as List).cast<Map<String, dynamic>>().where((a) => a['withdrawn'] != true).take(2).toList();
      }),
    ]);
    return home;
  }

  void _push(BuildContext context, String title, Widget body) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: body)));
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<_StudentHome>(
      load: _load,
      builder: (context, h, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            _NextClassCard(session: h.nextClass, onSeeAll: () => onOpenTab(HomeTab.live)),
            const SizedBox(height: 20),
            if (h.continueCourse != null) ...[
              _ContinueCard(progress: h.continueCourse!),
              const SizedBox(height: 20),
            ],
            Row(children: [
              _StatTile(
                value: h.attendancePercent == null ? '–' : '${h.attendancePercent!.round()}%',
                label: 'Attendance',
                onTap: () => _push(context, 'My progress', const ProgressScreen()),
              ),
              const SizedBox(width: 14),
              _StatTile(value: h.testsDue?.toString() ?? '–', label: 'Tests due', onTap: () => onOpenTab(HomeTab.tests)),
              const SizedBox(width: 14),
              _StatTile(
                value: h.feesDue == null ? '–' : formatRupees(h.feesDue!),
                label: 'Fees due',
                onTap: () => _push(context, 'Fees', const FinanceScreen()),
              ),
            ]),
            const SizedBox(height: 20),
            Row(children: [
              const Expanded(child: Text('Announcements', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
              TextButton(onPressed: () => _push(context, 'Announcements', const AnnouncementsScreen()), child: const Text('See all')),
            ]),
            NeuBox(
              depth: NeuDepth.pressed,
              radius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(children: [
                if (h.news.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No announcements.', style: TextStyle(color: AppColors.onSurfaceVariant)),
                  ),
                for (final a in h.news) _NewsRow(item: a),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _NextClassCard extends StatelessWidget {
  const _NextClassCard({required this.session, required this.onSeeAll, this.host = false});

  final Map<String, dynamic>? session;
  final VoidCallback onSeeAll;

  /// The trainer's own class: they start it rather than join it.
  final bool host;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final live = s?['status'] == 'LIVE';
    final label = s == null
        ? 'LIVE CLASSES'
        : live
            ? 'LIVE NOW'
            : 'NEXT LIVE CLASS · ${_when(s['sessionDate'] as String?, s['startTime'] as String?)}';
    return NeuBox(
      distance: 8,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        NeuLabel(label, color: live ? AppColors.error : AppColors.tertiary),
        const SizedBox(height: 6),
        Text(
          s == null ? 'No live class coming up' : (s['topic'] as String? ?? s['courseTitle'] as String? ?? 'Live class'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
        ),
        if (s != null) ...[
          const SizedBox(height: 4),
          Text([s['courseTitle'], s['batchCode']].where((e) => e != null).join(' · '),
              style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
        ],
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: s != null && s['joinable'] == true
              ? NeuButton(
                  primary: !live,
                  danger: live,
                  icon: Icons.videocam_outlined,
                  label: host ? (live ? 'Back to class' : 'Start class') : (live ? 'Join now' : 'Join class'),
                  onPressed: () => joinLiveClass(context, s),
                )
              : NeuButton(label: 'See schedule', onPressed: onSeeAll),
        ),
      ]),
    );
  }

  static String _when(String? date, String? time) => '${dayLabel(date)} ${clock12(time)}'.trim().toUpperCase();
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.progress});

  final Map<String, dynamic> progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final pct = ((p['progressPercent'] as num?) ?? 0).toDouble();
    final title = p['courseTitle'] as String? ?? 'Course #${p['courseId']}';
    return NeuBox(
      distance: 8,
      padding: const EdgeInsets.all(18),
      semanticLabel: 'Continue $title',
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => CourseDetailScreen(courseId: (p['courseId'] as num).toInt(), title: title)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const NeuLabel('Continue learning'),
        const SizedBox(height: 8),
        Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
        const SizedBox(height: 12),
        NeuProgress(value: pct / 100),
        const SizedBox(height: 10),
        Text('${p['completedLessons'] ?? 0} of ${p['totalLessons'] ?? 0} lessons · ${pct.round()}% done',
            style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
      ]),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.value, required this.label, required this.onTap});

  final String value;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: NeuBox(
        radius: 16,
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
        semanticLabel: '$label $value',
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
          ),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _NewsRow extends StatelessWidget {
  const _NewsRow({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final date = timeAgo(item['createdAt'] as String?);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          margin: const EdgeInsets.only(top: 6, right: 12),
          width: 8,
          height: 8,
          decoration: const BoxDecoration(color: AppColors.primary, shape: BoxShape.circle),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item['title'] as String? ?? '', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            const SizedBox(height: 2),
            Text([item['category'], date].where((e) => e != null && '$e'.isNotEmpty).join(' · '),
                style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }
}

/// What the trainer or staff home shows; each part loads on its own.
class _StaffHome {
  Map<String, dynamic>? nextClass;
  int classesToday = 0;
  int? batches;
  int? students;
  Map<String, dynamic>? summary;
  List<Map<String, dynamic>> news = const [];
}

/// Trainers and staff: the next class to start, their batches and students, and the institute summary if they may see it.
class _StaffDashboard extends StatelessWidget {
  const _StaffDashboard({required this.auth, required this.onOpenTab});

  final AuthService auth;
  final void Function(int tab) onOpenTab;

  static const _tiles = <(String, String)>[
    ('studentsAdmittedTotal', 'Students admitted'),
    ('enrollmentsTotal', 'Enrollments'),
    ('revenueCollectedTotal', 'Revenue collected'),
    ('installmentsOverdueTotal', 'Overdue installments'),
    ('certificatesIssuedTotal', 'Certificates issued'),
    ('placementsSelectedTotal', 'Placements'),
  ];

  Future<_StaffHome> _load() async {
    final api = auth.api.dio;
    final home = _StaffHome();
    Future<void> part(Future<void> Function() f) async {
      try {
        await f();
      } catch (_) {
        // Leave this part empty; the rest of the home still shows.
      }
    }

    await Future.wait([
      part(() async {
        final list = ((await api.get('/api/liveclass/upcoming')).data as List).cast<Map<String, dynamic>>();
        if (list.isNotEmpty) home.nextClass = list.firstWhere((s) => s['status'] == 'LIVE', orElse: () => list.first);
        home.classesToday = list.where((s) => dayLabel(s['sessionDate'] as String?) == 'Today').length;
      }),
      part(() async {
        final res = await api.get('/api/batches', queryParameters: {'page': 0, 'size': 100});
        final batches = (res.data['content'] as List).cast<Map<String, dynamic>>().where((b) => b['status'] != 'COMPLETED' && b['status'] != 'CANCELLED');
        home.batches = batches.length;
        home.students = batches.fold<int>(0, (sum, b) => sum + ((b['enrolledCount'] as num?) ?? 0).toInt());
      }),
      part(() async {
        // Only some roles may read the institute summary; for the rest this part stays empty.
        home.summary = (await api.get('/api/dashboard/summary')).data as Map<String, dynamic>;
      }),
      part(() async {
        final res = await api.get('/api/announcements', queryParameters: {'page': 0, 'size': 5});
        home.news = (res.data['content'] as List).cast<Map<String, dynamic>>().where((a) => a['withdrawn'] != true).take(2).toList();
      }),
    ]);
    return home;
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<_StaffHome>(
      load: _load,
      builder: (context, h, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            _NextClassCard(session: h.nextClass, host: true, onSeeAll: () => onOpenTab(HomeTab.live)),
            const SizedBox(height: 20),
            Row(children: [
              _StatTile(value: '${h.classesToday}', label: 'Classes today', onTap: () => onOpenTab(HomeTab.live)),
              const SizedBox(width: 14),
              _StatTile(value: h.batches?.toString() ?? '–', label: 'Batches', onTap: () => onOpenTab(HomeTab.batches)),
              const SizedBox(width: 14),
              _StatTile(value: h.students?.toString() ?? '–', label: 'Students', onTap: () => onOpenTab(HomeTab.batches)),
            ]),
            if (h.summary != null) ...[
              const SizedBox(height: 24),
              const Text('Institute', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
              const SizedBox(height: 12),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: 1.6,
                padding: const EdgeInsets.all(2),
                children: [
                  for (final (key, label) in _tiles)
                    NeuBox(
                      radius: 16,
                      padding: const EdgeInsets.all(14),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            key == 'revenueCollectedTotal' && h.summary![key] is num ? formatRupees(h.summary![key] as num) : '${h.summary![key] ?? 0}',
                            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(label, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                      ]),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 20),
            Row(children: [
              const Expanded(child: Text('Announcements', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
              TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => Scaffold(appBar: AppBar(title: const Text('Announcements')), body: const AnnouncementsScreen()),
                )),
                child: const Text('See all'),
              ),
            ]),
            NeuBox(
              depth: NeuDepth.pressed,
              radius: 16,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Column(children: [
                if (h.news.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No announcements.', style: TextStyle(color: AppColors.onSurfaceVariant)),
                  ),
                for (final a in h.news) _NewsRow(item: a),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
