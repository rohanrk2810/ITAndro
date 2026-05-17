import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

/// Students: open jobs and their own applications. Companies, jobs and stages are run from the web app.
class PlacementsScreen extends StatelessWidget {
  const PlacementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.read<AuthService>().user!.role != 'STUDENT') {
      return const Center(
        child: Padding(padding: EdgeInsets.all(24), child: Text('The placement desk is available on the web app.', textAlign: TextAlign.center)),
      );
    }
    return const _JobsAndApplications();
  }
}

class _JobsAndApplications extends StatefulWidget {
  const _JobsAndApplications();

  @override
  State<_JobsAndApplications> createState() => _JobsAndApplicationsState();
}

class _JobsAndApplicationsState extends State<_JobsAndApplications> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: NeuSegmented(labels: const ['Jobs', 'My applications'], selected: _tab, onChanged: (i) => setState(() => _tab = i)),
      ),
      Expanded(child: IndexedStack(index: _tab, children: const [_JobsTab(), _ApplicationsTab()])),
    ]);
  }
}

const _muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);

String _stage(String s) {
  if (s.isEmpty) return s;
  final w = s.replaceAll('_', ' ').toLowerCase();
  return w[0].toUpperCase() + w.substring(1);
}

Color _stageColor(String s) => switch (s) {
      'SELECTED' => const Color(0xFF2E7D32),
      'REJECTED' || 'WITHDRAWN' => AppColors.error,
      _ => AppColors.primaryText,
    };

class _JobsTab extends StatefulWidget {
  const _JobsTab();

  @override
  State<_JobsTab> createState() => _JobsTabState();
}

class _JobsTabState extends State<_JobsTab> {
  Key _refresh = UniqueKey();

  Future<void> _apply(Map<String, dynamic> job) async {
    final api = context.read<AuthService>().api.dio;
    final messenger = ScaffoldMessenger.of(context);
    final note = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Apply: ${job['title']}'),
        content: TextField(controller: note, maxLines: 4, decoration: const InputDecoration(labelText: 'Cover note (optional)', border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Apply')),
        ],
      ),
    );
    final text = note.text.trim();
    note.dispose();
    if (go != true) return;
    try {
      await api.post('/api/jobs/${job['id']}/apply', data: {if (text.isNotEmpty) 'coverNote': text});
      messenger.showSnackBar(const SnackBar(content: Text('Application sent.')));
      if (mounted) setState(() => _refresh = UniqueKey());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not apply.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      key: _refresh,
      load: () async => (await api.get('/api/jobs', queryParameters: {'status': 'OPEN', 'page': 0, 'size': 50})).data['content'] as List,
      isEmpty: (j) => j.isEmpty,
      emptyText: 'No open jobs right now.',
      builder: (context, jobs, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          itemCount: jobs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 18),
          itemBuilder: (context, i) {
            final j = jobs[i] as Map<String, dynamic>;
            final applied = j['myApplicationStage'] != null;
            final eligible = j['eligible'] != false;
            final reasons = (j['ineligibleReasons'] as List?)?.cast<String>() ?? const [];
            return NeuBox(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(j['title'] as String? ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                const SizedBox(height: 4),
                Text('${j['companyName']} · ${j['jobType']}${j['location'] != null ? ' · ${j['location']}' : ''}', style: _muted),
                if (j['packageOffered'] != null || j['applicationDeadline'] != null) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (j['packageOffered'] != null) NeuLabel('${j['packageOffered']}', color: const Color(0xFF2E7D32)),
                    if (j['applicationDeadline'] != null) NeuLabel('Apply by ${dayLabel(j['applicationDeadline'] as String)}'),
                  ]),
                ],
                if (j['description'] != null) ...[
                  const SizedBox(height: 10),
                  Text(j['description'] as String, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.4)),
                ],
                if (!eligible && reasons.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Not eligible: ${reasons.join('; ')}', style: const TextStyle(fontSize: 13, color: AppColors.error)),
                ],
                const SizedBox(height: 16),
                applied
                    ? NeuBox(
                        depth: NeuDepth.pressed,
                        radius: 14,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: Text('Applied · ${_stage('${j['myApplicationStage']}')}',
                              style: const TextStyle(fontWeight: FontWeight.w500, color: AppColors.primaryText)),
                        ),
                      )
                    : NeuButton(primary: true, label: 'Apply', onPressed: eligible ? () => _apply(j) : null),
              ]),
            );
          },
        ),
      ),
    );
  }
}

class _ApplicationsTab extends StatefulWidget {
  const _ApplicationsTab();

  @override
  State<_ApplicationsTab> createState() => _ApplicationsTabState();
}

class _ApplicationsTabState extends State<_ApplicationsTab> {
  Key _refresh = UniqueKey();

  Future<void> _withdraw(Map<String, dynamic> a) async {
    final api = context.read<AuthService>().api.dio;
    final messenger = ScaffoldMessenger.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Withdraw application?'),
        content: Text('${a['jobTitle']} at ${a['companyName']}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Withdraw')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await api.post('/api/applications/${a['id']}/withdraw');
      if (mounted) setState(() => _refresh = UniqueKey());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not withdraw.'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      key: _refresh,
      load: () async => (await api.get('/api/applications/me')).data as List,
      isEmpty: (a) => a.isEmpty,
      emptyText: 'You have not applied to any job yet.',
      builder: (context, apps, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          itemCount: apps.length,
          separatorBuilder: (_, __) => const SizedBox(height: 18),
          itemBuilder: (context, i) {
            final a = apps[i] as Map<String, dynamic>;
            final stage = a['stage'] as String? ?? '';
            final open = stage != 'SELECTED' && stage != 'REJECTED' && stage != 'WITHDRAWN';
            return NeuBox(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(a['jobTitle'] as String? ?? '', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
                  NeuLabel(_stage(stage), color: _stageColor(stage)),
                ]),
                const SizedBox(height: 4),
                Text('${a['companyName']} · applied ${timeAgo(a['appliedAt'] as String?)}', style: _muted),
                if (a['nextInterviewAt'] != null) ...[
                  const SizedBox(height: 6),
                  Text('Interview: ${(a['nextInterviewAt'] as String).replaceFirst('T', ' ').split('.').first}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.primaryText)),
                ],
                if (a['offerDetails'] != null) ...[
                  const SizedBox(height: 6),
                  Text('Offer: ${a['offerDetails']}', style: const TextStyle(fontSize: 14, color: Color(0xFF2E7D32))),
                ],
                if (open)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => _withdraw(a),
                      style: TextButton.styleFrom(foregroundColor: AppColors.error),
                      child: const Text('Withdraw'),
                    ),
                  ),
              ]),
            );
          },
        ),
      ),
    );
  }
}
