import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';
import 'attendance_screen.dart';

const _muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);
const _green = Color(0xFF2E7D32);

String _words(String? s) {
  if (s == null || s.isEmpty) return '';
  final w = s.replaceAll('_', ' ').toLowerCase();
  return w[0].toUpperCase() + w.substring(1);
}

Color _statusColor(String? s) => switch (s) {
      'ONGOING' || 'COMPLETED' => _green,
      'CANCELLED' => AppColors.error,
      _ => AppColors.primaryText,
    };

String _time(dynamic t) => clock12(t as String?);

/// Batches the signed-in trainer or staff member may see; the server narrows the list to what they own.
class BatchesScreen extends StatelessWidget {
  const BatchesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async => (await api.get('/api/batches', queryParameters: {'page': 0, 'size': 50})).data['content'] as List,
      isEmpty: (items) => items.isEmpty,
      emptyText: 'No batches yet.',
      builder: (context, items, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 18),
          itemBuilder: (context, i) {
            final b = items[i] as Map<String, dynamic>;
            final enrolled = (b['enrolledCount'] as num?) ?? 0;
            final capacity = (b['capacity'] as num?) ?? 0;
            return NeuBox(
              padding: const EdgeInsets.all(16),
              semanticLabel: b['name'] as String?,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => BatchDetailScreen(batch: b)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(b['name'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
                  NeuLabel(_words(b['status'] as String?), color: _statusColor(b['status'] as String?)),
                ]),
                const SizedBox(height: 4),
                Text('${b['courseTitle'] ?? ''} · ${b['batchCode'] ?? ''}', style: _muted),
                const SizedBox(height: 4),
                Text('${_time(b['startTime'])} – ${_time(b['endTime'])}${b['classDays'] != null ? ' · ${b['classDays']}' : ''}', style: _muted),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: NeuProgress(value: capacity == 0 ? 0 : (enrolled / capacity).clamp(0, 1).toDouble(), height: 8)),
                  const SizedBox(width: 12),
                  Text('$enrolled/$capacity students', style: _muted),
                ]),
              ]),
            );
          },
        ),
      ),
    );
  }
}

/// One batch: its class sessions (tap one to take attendance), the students, and attendance so far.
class BatchDetailScreen extends StatefulWidget {
  const BatchDetailScreen({super.key, required this.batch});

  final Map<String, dynamic> batch;

  @override
  State<BatchDetailScreen> createState() => _BatchDetailScreenState();
}

class _BatchDetailScreenState extends State<BatchDetailScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final b = widget.batch;
    final id = (b['id'] as num).toInt();
    return Scaffold(
      appBar: AppBar(title: Text(b['name'] as String? ?? 'Batch', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: NeuSegmented(labels: const ['Classes', 'Students', 'Attendance'], selected: _tab, onChanged: (i) => setState(() => _tab = i)),
        ),
        Expanded(
          child: IndexedStack(index: _tab, children: [
            _Sessions(batchId: id),
            _Students(batchId: id),
            _AttendanceSummary(batchId: id),
          ]),
        ),
      ]),
    );
  }
}

class _Sessions extends StatelessWidget {
  const _Sessions({required this.batchId});

  final int batchId;

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async {
        final list = ((await api.get('/api/batches/$batchId/sessions')).data as List).cast<Map<String, dynamic>>();
        // Today first, then what is coming, then what is past, newest first.
        final today = DateUtils.dateOnly(DateTime.now());
        int rank(Map<String, dynamic> s) {
          final d = DateTime.tryParse(s['sessionDate'] as String? ?? '');
          if (d == null) return 2;
          return d == today ? 0 : d.isAfter(today) ? 1 : 2;
        }

        list.sort((a, b) {
          final r = rank(a).compareTo(rank(b));
          if (r != 0) return r;
          final c = '${a['sessionDate']} ${a['startTime']}'.compareTo('${b['sessionDate']} ${b['startTime']}');
          return rank(a) == 2 ? -c : c;
        });
        return list;
      },
      isEmpty: (s) => s.isEmpty,
      emptyText: 'No classes scheduled.',
      builder: (context, sessions, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          itemCount: sessions.length,
          separatorBuilder: (_, __) => const SizedBox(height: 14),
          itemBuilder: (context, i) {
            final s = sessions[i] as Map<String, dynamic>;
            final cancelled = s['status'] == 'CANCELLED';
            final isToday = dayLabel(s['sessionDate'] as String?) == 'Today';
            return NeuBox(
              padding: const EdgeInsets.all(14),
              depth: isToday ? NeuDepth.raised : NeuDepth.flat,
              semanticLabel: '${s['sessionDate']}',
              onTap: cancelled
                  ? null
                  : () async {
                      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => AttendanceScreen(session: s)));
                      if (saved == true) await reload();
                    },
              child: Row(children: [
                Icon(s['live'] == true ? Icons.videocam_outlined : Icons.event_outlined,
                    color: isToday ? AppColors.primaryText : AppColors.onSurfaceVariant),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${dayLabel(s['sessionDate'] as String?)} · ${_time(s['startTime'])} – ${_time(s['endTime'])}',
                        style: TextStyle(fontSize: 15, fontWeight: isToday ? FontWeight.w600 : FontWeight.w500)),
                    if ((s['topic'] ?? s['mode']) != null) Text('${s['topic'] ?? _words(s['mode'] as String?)}', style: _muted),
                  ]),
                ),
                NeuLabel(_words(s['status'] as String?), color: cancelled ? AppColors.error : AppColors.onSurfaceVariant),
                if (!cancelled) const Icon(Icons.chevron_right, color: AppColors.outline),
              ]),
            );
          },
        ),
      ),
    );
  }
}

class _Students extends StatelessWidget {
  const _Students({required this.batchId});

  final int batchId;

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async => (await api.get('/api/batches/$batchId/students')).data as List,
      isEmpty: (s) => s.isEmpty,
      emptyText: 'No students enrolled.',
      builder: (context, students, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            NeuBox(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [
                for (final (i, s) in students.cast<Map<String, dynamic>>().indexed) ...[
                  if (i > 0) const Divider(height: 1, color: AppColors.surfaceContainer),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s['studentName'] as String? ?? ''),
                    subtitle: Text(s['studentCode'] as String? ?? '', style: _muted),
                    trailing: NeuLabel(_words(s['status'] as String?),
                        color: s['status'] == 'ACTIVE' || s['status'] == 'ENROLLED' ? _green : AppColors.onSurfaceVariant),
                  ),
                ],
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttendanceSummary extends StatelessWidget {
  const _AttendanceSummary({required this.batchId});

  final int batchId;

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async => (await api.get('/api/attendance/batches/$batchId')).data as List,
      isEmpty: (a) => a.isEmpty,
      emptyText: 'No attendance recorded yet.',
      builder: (context, rows, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          itemCount: rows.length,
          separatorBuilder: (_, __) => const SizedBox(height: 14),
          itemBuilder: (context, i) {
            final r = rows[i] as Map<String, dynamic>;
            final pct = r['attendancePercent'] as num?;
            final low = r['belowThreshold'] == true;
            return NeuBox(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(r['studentName'] as String? ?? '', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
                  Text(pct == null ? '–' : '${pct.round()}%',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: low ? AppColors.error : _green)),
                ]),
                const SizedBox(height: 8),
                NeuProgress(value: pct == null ? 0 : (pct / 100).clamp(0, 1).toDouble(), height: 8),
                const SizedBox(height: 6),
                Text('${r['attendedSessions']} of ${r['totalSessions']} classes${low ? ' · below the minimum' : ''}',
                    style: TextStyle(fontSize: 12, color: low ? AppColors.error : AppColors.onSurfaceVariant)),
              ]),
            );
          },
        ),
      ),
    );
  }
}
