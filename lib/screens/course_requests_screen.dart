import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';
import 'courses_screen.dart';

const _muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);
const _green = Color(0xFF2E7D32);

(String, Color) _status(String? s) => switch (s) {
      'APPROVED' => ('Approved', _green),
      'REJECTED' => ('Not approved', AppColors.error),
      'CANCELLED' => ('Withdrawn', AppColors.onSurfaceVariant),
      _ => ('Waiting', AppColors.primaryText),
    };

String _fee(num? fee) => fee == null || fee <= 0 ? 'Told after you join a batch' : formatRupees(fee);

/// Every published course, so a student can open one they are not in and ask to join.
class CourseCatalogScreen extends StatelessWidget {
  const CourseCatalogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return Scaffold(
      appBar: AppBar(title: const Text('All courses')),
      body: AsyncBody<List<dynamic>>(
        load: () async => (await api.get('/api/courses', queryParameters: {'status': 'PUBLISHED', 'page': 0, 'size': 100})).data['content'] as List,
        isEmpty: (c) => c.isEmpty,
        emptyText: 'No courses are open yet.',
        builder: (context, items, reload) => RefreshIndicator(
          onRefresh: reload,
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 18),
            itemBuilder: (context, i) {
              final c = items[i] as Map<String, dynamic>;
              final meta = [c['code'], c['level'], if (c['durationHours'] != null) '${c['durationHours']} h'].where((e) => e != null).join(' · ');
              return NeuBox(
                padding: const EdgeInsets.all(16),
                semanticLabel: c['title'] as String?,
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => CourseDetailScreen(courseId: (c['id'] as num).toInt(), title: c['title'] as String? ?? ''),
                )),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c['title'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 4),
                      Text(meta, style: _muted),
                      if (c['fee'] != null) ...[
                        const SizedBox(height: 4),
                        Text(_fee(c['fee'] as num?), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.primaryText)),
                      ],
                    ]),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.outline),
                ]),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Shown to a student on a course they are not in: where their request stands, or a form to ask to join.
class RequestToJoin extends StatefulWidget {
  const RequestToJoin({super.key, required this.course});

  final Map<String, dynamic> course;

  @override
  State<RequestToJoin> createState() => _RequestToJoinState();
}

class _RequestToJoinState extends State<RequestToJoin> {
  final _message = TextEditingController();
  int? _batchId;
  bool _busy = false;
  Key _refresh = UniqueKey();

  int get _courseId => (widget.course['id'] as num).toInt();

  @override
  void dispose() {
    _message.dispose();
    super.dispose();
  }

  Future<(Map<String, dynamic>?, List<Map<String, dynamic>>)> _load() async {
    final api = context.read<AuthService>().api.dio;
    final mine = ((await api.get('/api/course-requests/mine')).data as List).cast<Map<String, dynamic>>();
    final latest = mine.where((r) => r['courseId'] == _courseId).firstOrNull;
    // Batches only help the form; without them the student can still ask with no preference.
    final batches = await api.get('/api/batches', queryParameters: {'courseId': _courseId}).then(
          (r) => (r.data['content'] as List).cast<Map<String, dynamic>>().where((b) => b['status'] == 'PLANNED' || b['status'] == 'ONGOING').toList(),
          onError: (_) => <Map<String, dynamic>>[],
        );
    return (latest, batches);
  }

  Future<void> _send() async {
    final api = context.read<AuthService>().api.dio;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await api.post('/api/course-requests', data: {
        'courseId': _courseId,
        if (_batchId != null) 'batchId': _batchId,
        if (_message.text.trim().isNotEmpty) 'message': _message.text.trim(),
      });
      messenger.showSnackBar(const SnackBar(content: Text('Request sent. You will be told when it is decided.')));
      _message.clear();
      if (mounted) setState(() => _refresh = UniqueKey());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not send the request.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<(Map<String, dynamic>?, List<Map<String, dynamic>>)>(
      key: _refresh,
      load: _load,
      builder: (context, data, _) {
        final (latest, batches) = data;
        final status = latest?['status'] as String?;
        if (latest != null && (status == 'PENDING' || status == 'APPROVED')) {
          final (label, color) = _status(status);
          return NeuBox(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Text('Your request', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                const SizedBox(width: 10),
                NeuLabel(label, color: color),
              ]),
              const SizedBox(height: 8),
              Text(
                status == 'PENDING'
                    ? 'Sent ${timeAgo(latest['createdAt'] as String?)}. An administrator will review it.'
                    : 'Approved. Pull down to refresh; the lessons open once you are in a batch.',
                style: _muted,
              ),
            ]),
          );
        }
        return NeuBox(
          padding: const EdgeInsets.all(18),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Join ${widget.course['title'] ?? 'this course'}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
            const SizedBox(height: 6),
            const Text('Send a request to the institute. Once it is approved you are added to a batch and the lessons open up.', style: _muted),
            const SizedBox(height: 12),
            Text('Course fee: ${_fee(widget.course['fee'] as num?)}', style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            if (latest != null) ...[
              const SizedBox(height: 10),
              Text('Your last request was ${_status(status).$1.toLowerCase()}${latest['decisionNote'] != null ? ': ${latest['decisionNote']}' : ''}. You can ask again.',
                  style: const TextStyle(fontSize: 13, color: AppColors.error)),
            ],
            if (batches.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text('Preferred batch (optional)', style: _muted),
              const SizedBox(height: 8),
              NeuBox(
                depth: NeuDepth.pressed,
                radius: 14,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int?>(
                    isExpanded: true,
                    value: _batchId,
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('No preference')),
                      for (final b in batches)
                        DropdownMenuItem<int?>(
                          value: (b['id'] as num).toInt(),
                          child: Text('${b['name']} · starts ${dayLabel(b['startDate'] as String?)} · ${b['enrolledCount']}/${b['capacity']} seats',
                              overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => setState(() => _batchId = v),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            NeuBox(
              depth: NeuDepth.pressed,
              radius: 14,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              child: TextField(
                controller: _message,
                minLines: 2,
                maxLines: 5,
                maxLength: 1000,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  counterText: '',
                  hintText: 'Anything the institute should know (optional)',
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: NeuButton(primary: true, label: 'Request to join', busy: _busy, onPressed: _busy ? null : _send),
            ),
          ]),
        );
      },
    );
  }
}

/// A student's own course requests, newest first, with withdraw for those still waiting.
class MyCourseRequestsScreen extends StatefulWidget {
  const MyCourseRequestsScreen({super.key});

  @override
  State<MyCourseRequestsScreen> createState() => _MyCourseRequestsScreenState();
}

class _MyCourseRequestsScreenState extends State<MyCourseRequestsScreen> {
  Key _refresh = UniqueKey();

  Future<void> _withdraw(Map<String, dynamic> r) async {
    final api = context.read<AuthService>().api.dio;
    final messenger = ScaffoldMessenger.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Withdraw this request?'),
        content: Text('${r['courseTitle'] ?? 'Course #${r['courseId']}'}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Withdraw')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await api.post('/api/course-requests/${r['id']}/cancel');
      messenger.showSnackBar(const SnackBar(content: Text('Request withdrawn.')));
      if (mounted) setState(() => _refresh = UniqueKey());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not withdraw the request.'))));
    }
  }

  void _openCourse(Map<String, dynamic> r) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => CourseDetailScreen(courseId: (r['courseId'] as num).toInt(), title: r['courseTitle'] as String? ?? ''),
      ));

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: SizedBox(
          width: double.infinity,
          child: NeuButton(
            icon: Icons.explore_outlined,
            label: 'Browse all courses',
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CourseCatalogScreen()));
              if (mounted) setState(() => _refresh = UniqueKey());
            },
          ),
        ),
      ),
      Expanded(
        child: AsyncBody<List<dynamic>>(
          key: _refresh,
          load: () async => (await api.get('/api/course-requests/mine')).data as List,
          isEmpty: (r) => r.isEmpty,
          emptyText: 'No requests yet. Open a course and tap Request to join.',
          builder: (context, items, reload) => RefreshIndicator(
            onRefresh: reload,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 18),
              itemBuilder: (context, i) {
                final r = items[i] as Map<String, dynamic>;
                final status = r['status'] as String?;
                final (label, color) = _status(status);
                return NeuBox(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(r['courseTitle'] as String? ?? 'Course #${r['courseId']}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                      ),
                      NeuLabel(label, color: color),
                    ]),
                    const SizedBox(height: 4),
                    Text('Sent ${timeAgo(r['createdAt'] as String?)}', style: _muted),
                    if (r['message'] != null) ...[
                      const SizedBox(height: 8),
                      Text(r['message'] as String, style: const TextStyle(fontSize: 14)),
                    ],
                    if (r['decisionNote'] != null) ...[
                      const SizedBox(height: 8),
                      Text('${r['decidedByName'] ?? 'The institute'}: ${r['decisionNote']}', style: _muted),
                    ],
                    if (status != 'CANCELLED') ...[
                      const SizedBox(height: 12),
                      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                        if (status == 'PENDING')
                          TextButton(
                            onPressed: () => _withdraw(r),
                            style: TextButton.styleFrom(foregroundColor: AppColors.error),
                            child: const Text('Withdraw'),
                          ),
                        if (status == 'APPROVED') TextButton(onPressed: () => _openCourse(r), child: const Text('Open the course')),
                        if (status == 'REJECTED') TextButton(onPressed: () => _openCourse(r), child: const Text('Ask again')),
                      ]),
                    ],
                  ]),
                );
              },
            ),
          ),
        ),
      ),
    ]);
  }
}
