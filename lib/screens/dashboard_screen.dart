import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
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
        child: auth.user!.role == 'STUDENT' ? _StudentDashboard(auth: auth, onOpenTab: onOpenTab) : _StaffDashboard(auth: auth),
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
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: Row(children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: AppColors.primaryContainer,
          foregroundColor: AppColors.onPrimaryContainer,
          child: Text(_initials, style: const TextStyle(fontWeight: FontWeight.w500)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_hello, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
            Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
          ]),
        ),
        const NotificationBell(),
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
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            _NextClassCard(session: h.nextClass, onSeeAll: () => onOpenTab(HomeTab.live)),
            const SizedBox(height: 16),
            if (h.continueCourse != null) ...[
              _ContinueCard(progress: h.continueCourse!),
              const SizedBox(height: 16),
            ],
            Row(children: [
              _StatTile(
                value: h.attendancePercent == null ? '–' : '${h.attendancePercent!.round()}%',
                label: 'Attendance',
                onTap: () => _push(context, 'My progress', const ProgressScreen()),
              ),
              const SizedBox(width: 8),
              _StatTile(value: h.testsDue?.toString() ?? '–', label: 'Tests due', onTap: () => onOpenTab(HomeTab.tests)),
              const SizedBox(width: 8),
              _StatTile(
                value: h.feesDue == null ? '–' : formatRupees(h.feesDue!),
                label: 'Fees due',
                onTap: () => _push(context, 'Fees', const FinanceScreen()),
              ),
            ]),
            const SizedBox(height: 16),
            Row(children: [
              const Expanded(child: Text('Announcements', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
              TextButton(onPressed: () => _push(context, 'Announcements', const AnnouncementsScreen()), child: const Text('See all')),
            ]),
            if (h.news.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No announcements.', style: TextStyle(color: AppColors.onSurfaceVariant)),
              ),
            for (final a in h.news) _NewsRow(item: a),
          ],
        ),
      ),
    );
  }
}

class _NextClassCard extends StatelessWidget {
  const _NextClassCard({required this.session, required this.onSeeAll});

  final Map<String, dynamic>? session;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final live = s?['status'] == 'LIVE';
    final label = s == null
        ? 'LIVE CLASSES'
        : live
            ? 'LIVE NOW'
            : 'NEXT LIVE CLASS · ${_when(s['sessionDate'] as String?, s['startTime'] as String?)}';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.tertiaryContainer, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: 0.5, color: AppColors.onTertiaryContainer)),
        const SizedBox(height: 6),
        Text(
          s == null ? 'No live class coming up' : (s['topic'] as String? ?? s['courseTitle'] as String? ?? 'Live class'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500, color: AppColors.onTertiaryContainer),
        ),
        if (s != null) ...[
          const SizedBox(height: 4),
          Text([s['courseTitle'], s['batchCode']].where((e) => e != null).join(' · '),
              style: const TextStyle(fontSize: 14, color: AppColors.onTertiaryContainer)),
        ],
        const SizedBox(height: 12),
        if (s != null && s['joinable'] == true)
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: live ? AppColors.error : AppColors.tertiary, minimumSize: const Size(0, 40)),
            onPressed: () => joinLiveClass(context, s),
            icon: const Icon(Icons.videocam_outlined, size: 18),
            label: Text(live ? 'Join now' : 'Join class'),
          )
        else
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: AppColors.tertiary, minimumSize: const Size(0, 40)),
            onPressed: onSeeAll,
            child: const Text('See schedule'),
          ),
      ]),
    );
  }

  /// "TODAY 6:00 PM", "TOMORROW 10:30 AM" or "12 DEC 6:00 PM" from the API's ISO date and HH:mm[:ss] time.
  static String _when(String? date, String? time) {
    final d = date == null ? null : DateTime.tryParse(date);
    var day = date ?? '';
    if (d != null) {
      final today = DateUtils.dateOnly(DateTime.now());
      final diff = DateUtils.dateOnly(d).difference(today).inDays;
      const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
      day = diff == 0 ? 'TODAY' : diff == 1 ? 'TOMORROW' : '${d.day} ${months[d.month - 1]}';
    }
    final parts = (time ?? '').split(':');
    if (parts.length < 2) return day;
    final h = int.tryParse(parts[0]) ?? 0;
    final clock = '${h % 12 == 0 ? 12 : h % 12}:${parts[1]} ${h < 12 ? 'AM' : 'PM'}';
    return '$day $clock';
  }
}

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.progress});

  final Map<String, dynamic> progress;

  @override
  Widget build(BuildContext context) {
    final p = progress;
    final pct = ((p['progressPercent'] as num?) ?? 0).toDouble();
    final title = p['courseTitle'] as String? ?? 'Course #${p['courseId']}';
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => CourseDetailScreen(courseId: (p['courseId'] as num).toInt(), title: title)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('CONTINUE LEARNING',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, letterSpacing: 0.5, color: AppColors.onSurfaceVariant)),
            const SizedBox(height: 8),
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            const SizedBox(height: 10),
            ClipRRect(borderRadius: BorderRadius.circular(2), child: LinearProgressIndicator(value: pct / 100, minHeight: 4)),
            const SizedBox(height: 8),
            Text('${p['completedLessons'] ?? 0} of ${p['totalLessons'] ?? 0} lessons · ${pct.round()}% done',
                style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
          ]),
        ),
      ),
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
      child: Material(
        color: AppColors.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w500)),
              ),
              const SizedBox(height: 4),
              Text(label, style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _NewsRow extends StatelessWidget {
  const _NewsRow({required this.item});

  final Map<String, dynamic> item;

  @override
  Widget build(BuildContext context) {
    final date = (item['createdAt'] as String? ?? '').split('T').first;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.outlineVariant))),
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

/// ₹ with Indian digit grouping and no paise: 4500 → ₹4,500, 125000 → ₹1,25,000.
String formatRupees(num amount) {
  final digits = amount.round().abs().toString();
  var out = digits;
  if (digits.length > 3) {
    final head = digits.substring(0, digits.length - 3);
    final tail = digits.substring(digits.length - 3);
    final groups = <String>[];
    for (var i = head.length; i > 0; i -= 2) {
      groups.insert(0, head.substring(i - 2 < 0 ? 0 : i - 2, i));
    }
    out = '${groups.join(',')},$tail';
  }
  return '${amount < 0 ? '-' : ''}₹$out';
}

class _StaffDashboard extends StatelessWidget {
  const _StaffDashboard({required this.auth});

  final AuthService auth;

  static const _tiles = <(String, String)>[
    ('studentsAdmittedTotal', 'Students admitted'),
    ('enrollmentsTotal', 'Enrollments'),
    ('revenueCollectedTotal', 'Revenue collected'),
    ('installmentsOverdueTotal', 'Overdue installments'),
    ('certificatesIssuedTotal', 'Certificates issued'),
    ('placementsSelectedTotal', 'Placements'),
  ];

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => (await auth.api.dio.get('/api/dashboard/summary')).data as Map<String, dynamic>,
      builder: (context, s, reload) => RefreshIndicator(
        onRefresh: reload,
        child: GridView.count(
          padding: const EdgeInsets.all(16),
          crossAxisCount: 2,
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.5,
          children: [
            for (final (key, label) in _tiles)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.surfaceContainer, borderRadius: BorderRadius.circular(12)),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${s[key] ?? 0}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 4),
                  Text(label, style: const TextStyle(color: AppColors.onSurfaceVariant)),
                ]),
              ),
          ],
        ),
      ),
    );
  }
}
