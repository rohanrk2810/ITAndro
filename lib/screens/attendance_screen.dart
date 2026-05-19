import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

const _statuses = ['PRESENT', 'ABSENT', 'LATE', 'EXCUSED'];

/// Marks one class session: the batch roster, each student defaulting to what is already recorded, else PRESENT.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key, required this.session});

  final Map<String, dynamic> session;

  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final Map<int, String> _marks = {};
  final _reason = TextEditingController();
  bool _saving = false;

  int get _sessionId => (widget.session['id'] as num).toInt();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<(List<dynamic>, List<dynamic>)> _load() async {
    final api = context.read<AuthService>().api.dio;
    final roster = (await api.get('/api/batches/${widget.session['batchId']}/students')).data as List;
    final marked = (await api.get('/api/sessions/$_sessionId/attendance')).data as List;
    _marks.clear();
    for (final a in marked.cast<Map<String, dynamic>>()) {
      _marks[(a['studentId'] as num).toInt()] = a['status'] as String;
    }
    return (roster, marked);
  }

  Future<void> _save(List<dynamic> roster, bool alreadyMarked) async {
    final api = context.read<AuthService>().api.dio;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (alreadyMarked && _reason.text.trim().isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Attendance was already marked. Enter a reason for the correction.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final entries = [
        for (final s in roster.cast<Map<String, dynamic>>())
          {'studentId': s['studentId'], 'status': _marks[(s['studentId'] as num).toInt()] ?? 'PRESENT'},
      ];
      await api.post('/api/sessions/$_sessionId/attendance', data: {
        'entries': entries,
        if (alreadyMarked) 'correctionReason': _reason.text.trim(),
      });
      messenger.showSnackBar(const SnackBar(content: Text('Attendance saved.')));
      navigator.pop(true);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not save attendance.'))));
      if (mounted) setState(() => _saving = false);
    }
  }

  void _markAll(List<dynamic> roster, String status) => setState(() {
        for (final st in roster.cast<Map<String, dynamic>>()) {
          _marks[(st['studentId'] as num).toInt()] = status;
        }
      });

  static Color _color(String status) => switch (status) {
        'PRESENT' => const Color(0xFF2E7D32),
        'ABSENT' => AppColors.error,
        'LATE' => AppColors.primaryText,
        _ => AppColors.tertiary,
      };

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    const muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);
    return Scaffold(
      appBar: AppBar(title: Text('Attendance · ${dayLabel(s['sessionDate'] as String?)}')),
      body: AsyncBody<(List<dynamic>, List<dynamic>)>(
        load: _load,
        isEmpty: (d) => d.$1.isEmpty,
        emptyText: 'No students in this batch.',
        builder: (context, data, _) {
          final (roster, marked) = data;
          final already = marked.isNotEmpty;
          final students = roster.cast<Map<String, dynamic>>();
          final counts = {for (final x in _statuses) x: 0};
          for (final st in students) {
            final m = _marks[(st['studentId'] as num).toInt()] ?? 'PRESENT';
            counts[m] = counts[m]! + 1;
          }
          return Column(children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                children: [
                  NeuBox(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${clock12(s['startTime'] as String?)} – ${clock12(s['endTime'] as String?)}${s['topic'] != null ? ' · ${s['topic']}' : ''}',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final x in _statuses) NeuLabel('${counts[x]} ${x.toLowerCase()}', color: _color(x)),
                      ]),
                      if (already) ...[
                        const SizedBox(height: 10),
                        const Text('Already marked. Changing it needs a reason.', style: TextStyle(fontSize: 13, color: AppColors.error)),
                      ],
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(child: NeuButton(label: 'All present', icon: Icons.done_all, onPressed: () => _markAll(roster, 'PRESENT'))),
                        const SizedBox(width: 12),
                        Expanded(child: NeuButton(label: 'All absent', onPressed: () => _markAll(roster, 'ABSENT'))),
                      ]),
                    ]),
                  ),
                  const SizedBox(height: 18),
                  for (final st in students) ...[
                    NeuBox(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(st['studentName'] as String? ?? '', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                        if (st['studentCode'] != null) Text(st['studentCode'] as String, style: muted),
                        const SizedBox(height: 10),
                        Row(children: [
                          for (final (i, x) in _statuses.indexed) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(child: _choice(st, x)),
                          ],
                        ]),
                      ]),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (already)
                    NeuBox(
                      depth: NeuDepth.pressed,
                      radius: 14,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                      child: TextField(
                        controller: _reason,
                        decoration: const InputDecoration(
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          hintText: 'Reason for the correction',
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: NeuButton(
                    primary: true,
                    label: 'Save attendance',
                    busy: _saving,
                    onPressed: _saving ? null : () => _save(roster, already),
                  ),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _choice(Map<String, dynamic> st, String status) {
    final id = (st['studentId'] as num).toInt();
    final on = (_marks[id] ?? 'PRESENT') == status;
    final label = status[0] + status.substring(1).toLowerCase();
    return NeuBox(
      depth: on ? NeuDepth.pressed : NeuDepth.raised,
      radius: 12,
      distance: 3,
      padding: const EdgeInsets.symmetric(vertical: 9),
      semanticLabel: '$label ${st['studentName'] ?? ''}',
      onTap: () => setState(() => _marks[id] = status),
      child: Center(
        child: Text(label,
            maxLines: 1,
            style: TextStyle(fontSize: 12, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? _color(status) : AppColors.onSurfaceVariant)),
      ),
    );
  }
}
