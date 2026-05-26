import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';
import '../widgets/offline_video.dart';
import 'live_room_screen.dart';
import 'monitor_gate_screen.dart';

/// Live classes: Upcoming (a class running now on top, then by day) and Past (with the recording, once there is one).
class LiveClassesScreen extends StatefulWidget {
  const LiveClassesScreen({super.key});

  @override
  State<LiveClassesScreen> createState() => _LiveClassesScreenState();
}

class _LiveClassesScreenState extends State<LiveClassesScreen> {
  bool _past = false;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: NeuBox(
          depth: NeuDepth.pressed,
          radius: 24,
          padding: const EdgeInsets.all(4),
          child: Row(children: [
            for (final (past, label) in const [(false, 'Upcoming'), (true, 'Past and recordings')])
              Expanded(
                child: NeuBox(
                  depth: _past == past ? NeuDepth.raised : NeuDepth.flat,
                  radius: 20,
                  distance: 3,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  onTap: () => setState(() => _past = past),
                  semanticLabel: label,
                  child: Center(
                    child: Text(label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: _past == past ? AppColors.primaryText : AppColors.onSurfaceVariant,
                        )),
                  ),
                ),
              ),
          ]),
        ),
      ),
      Expanded(
        child: IndexedStack(index: _past ? 1 : 0, children: const [_Upcoming(), _Past()]),
      ),
    ]);
  }
}

/// Joins a class: LiveKit rooms open in the app, an outside link (Meet, Zoom) opens in its own app.
Future<void> joinLiveClass(BuildContext context, Map<String, dynamic> s) async {
  final auth = context.read<AuthService>();
  final api = auth.api.dio;
  final student = auth.user?.role == 'STUDENT';
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final res = await api.post('/api/liveclass/class-sessions/${s['classSessionId']}/join');
    final join = res.data as Map<String, dynamic>;
    final external = join['externalUrl'] as String?;
    if (external != null && external.isNotEmpty) {
      // Google Meet, Zoom and the like have no room or token here: hand over to the browser or the app.
      await launchUrl(Uri.parse(external), mode: LaunchMode.externalApplication);
      return;
    }
    // A student in a class with monitoring on goes through the same camera check as on the website.
    if (join['roomAdmin'] != true && student) {
      final settings = await api
          .get('/api/liveclass/class-sessions/${s['classSessionId']}/monitoring')
          .then((r) => r.data as Map<String, dynamic>?, onError: (_) => null);
      // If the setting cannot be read, behave as "off": a failed lookup must not lock a student out (as on the website).
      if (settings != null && settings['enabled'] == true) {
        await navigator.push(MaterialPageRoute(builder: (_) => MonitorGateScreen(join: join, settings: settings)));
        return;
      }
    }
    await navigator.push(MaterialPageRoute(builder: (_) => LiveRoomScreen(join: join)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not join the class.'))));
  }
}

class _Upcoming extends StatelessWidget {
  const _Upcoming();

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async => ((await api.get('/api/liveclass/upcoming')).data as List).cast<Map<String, dynamic>>(),
      isEmpty: (items) => items.isEmpty,
      emptyText: 'No upcoming live classes.',
      builder: (context, items, reload) {
        final live = items.where((s) => s['status'] == 'LIVE').toList();
        final later = items.where((s) => s['status'] != 'LIVE').toList();
        final days = <String, List<Map<String, dynamic>>>{};
        for (final s in later) {
          days.putIfAbsent(dayLabel(s['sessionDate'] as String?), () => []).add(s);
        }
        return RefreshIndicator(
          onRefresh: reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            children: [
              for (final s in live) ...[_LiveCard(session: s), const SizedBox(height: 20)],
              for (final MapEntry(key: day, value: list) in days.entries) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 8),
                  child: Text(day, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.onSurfaceVariant)),
                ),
                for (final s in list) ...[_ClassRow(session: s), const SizedBox(height: 16)],
              ],
            ],
          ),
        );
      },
    );
  }
}

String _classTitle(Map<String, dynamic> s) => s['topic'] as String? ?? s['courseTitle'] as String? ?? 'Live class';

String _classMeta(Map<String, dynamic> s) => [s['courseTitle'], s['batchCode']].where((e) => e != null && '$e'.isNotEmpty).join(' · ');

/// A class running now: red border, how long it has run, and a big Join button.
class _LiveCard extends StatelessWidget {
  const _LiveCard({required this.session});

  final Map<String, dynamic> session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final started = DateTime.tryParse(s['startedAt'] as String? ?? '');
    final minutes = started == null ? null : DateTime.now().difference(started.toLocal()).inMinutes;
    return NeuBox(
      distance: 8,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(color: AppColors.error, borderRadius: BorderRadius.circular(12)),
            child: const Text('● LIVE', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          if (minutes != null)
            Text(minutes < 1 ? 'Just started' : 'Started $minutes min ago',
                style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
        ]),
        const SizedBox(height: 8),
        Text(_classTitle(s), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
        const SizedBox(height: 2),
        Text(_classMeta(s), style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: NeuButton(
            danger: true,
            icon: Icons.videocam_outlined,
            label: 'Join now',
            onPressed: s['joinable'] == true ? () => joinLiveClass(context, s) : null,
          ),
        ),
      ]),
    );
  }
}

/// A class later on: start time on the left, topic and course, and Join once the room opens.
class _ClassRow extends StatelessWidget {
  const _ClassRow({required this.session});

  final Map<String, dynamic> session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    final clock = clock12(s['startTime'] as String?).split(' ');
    return NeuBox(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      child: Row(children: [
          SizedBox(
            width: 52,
            child: Column(children: [
              Text(clock.first, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
              if (clock.length > 1) Text(clock[1], style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
            ]),
          ),
          Container(width: 1, height: 40, margin: const EdgeInsets.symmetric(horizontal: 12), color: AppColors.outlineVariant),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_classTitle(s), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(_classMeta(s), style: const TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant)),
            ]),
          ),
          if (s['joinable'] == true) NeuButton(primary: true, label: 'Join', onPressed: () => joinLiveClass(context, s)),
      ]),
    );
  }
}

class _Past extends StatelessWidget {
  const _Past();

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async => ((await api.get('/api/liveclass/past')).data as List).cast<Map<String, dynamic>>(),
      isEmpty: (items) => items.isEmpty,
      emptyText: 'No past classes.',
      builder: (context, items, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 16),
          itemBuilder: (context, i) {
            final s = items[i];
            final hasRecording = ((s['recordingBytes'] as num?) ?? 0) > 0;
            return NeuBox(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                title: Text(_classTitle(s), style: const TextStyle(fontWeight: FontWeight.w500)),
                subtitle: Text('${dayLabel(s['sessionDate'] as String?)}, ${clock12(s['startTime'] as String?)}\n${_classMeta(s)}'),
                isThreeLine: true,
                trailing: hasRecording
                    ? const Icon(Icons.play_circle_outline, color: AppColors.primaryText, size: 32)
                    : const Text('No recording', style: TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                onTap: hasRecording
                    ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RecordingScreen(session: s)))
                    : null,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A class's recording in the app's player. The server sends the whole file, so the first play waits for it to load.
class RecordingScreen extends StatelessWidget {
  const RecordingScreen({super.key, required this.session});

  final Map<String, dynamic> session;

  @override
  Widget build(BuildContext context) {
    final s = session;
    return Scaffold(
      appBar: AppBar(title: Text(_classTitle(s), maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: ListView(children: [
        OfflineAwareVideo(offlineKey: 'recording:${s['id']}', url: '/api/liveclass/sessions/${s['id']}/recording'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: DownloadVideoButton(
            offlineKey: 'recording:${s['id']}',
            url: '/api/liveclass/sessions/${s['id']}/recording',
            title: _classTitle(s),
            subtitle: 'Class recording · ${dayLabel(s['sessionDate'] as String?)}',
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_classTitle(s), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            Text('${dayLabel(s['sessionDate'] as String?)}, ${clock12(s['startTime'] as String?)} · ${_classMeta(s)}',
                style: const TextStyle(fontSize: 14, color: AppColors.onSurfaceVariant)),
          ]),
        ),
      ]),
    );
  }
}
