import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../core/api_client.dart';

/// The host's people sheet: what students may switch on, mute all, and per person mute or remove.
/// Everything goes through the server, which checks that the caller runs this class.
class LiveHostPanel extends StatefulWidget {
  const LiveHostPanel({super.key, required this.api, required this.liveSessionId});

  final Dio api;
  final int liveSessionId;

  @override
  State<LiveHostPanel> createState() => _LiveHostPanelState();
}

class _LiveHostPanelState extends State<LiveHostPanel> {
  Map<String, dynamic>? _controls;
  String? _error;
  bool _busy = false;

  String get _base => '/api/liveclass/sessions/${widget.liveSessionId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await widget.api.get('$_base/controls');
      if (mounted) {
        setState(() {
          _controls = res.data as Map<String, dynamic>;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorMessage(e, 'Could not load the people in the class.'));
    }
  }

  /// Runs one host action, then reloads the list. A [done] message is shown on success.
  Future<void> _act(Future<Response<dynamic>> Function() call, {String? done}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final res = await call();
      if (res.data is Map<String, dynamic> && (res.data as Map).containsKey('participants')) {
        if (mounted) setState(() => _controls = res.data as Map<String, dynamic>);
      } else {
        await _load();
      }
      if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'That did not work.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(Map<String, dynamic> p) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove ${p['displayName']}?'),
        content: const Text('Their time so far still counts. They can join again unless they are dropped from the batch.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
        ],
      ),
    );
    if (sure == true) await _act(() => widget.api.delete('$_base/participants/${p['userId']}'), done: 'Removed from the class.');
  }

  @override
  Widget build(BuildContext context) {
    final policy = _controls?['policy'] as Map<String, dynamic>?;
    final people = ((_controls?['participants'] as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .where((p) => p['inRoom'] == true && p['role'] == 'STUDENT')
        .toList();

    Widget policySwitch(String label, String key) => SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: policy?[key] == true,
          onChanged: _busy || policy == null ? null : (v) => _act(() => widget.api.put('$_base/policy', data: {key: v})),
        );

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
            child: Row(children: [
              Expanded(child: Text('Students in class (${people.length})', style: Theme.of(context).textTheme.titleMedium)),
              IconButton(tooltip: 'Refresh', onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh)),
            ]),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.all(20), child: Text(_error!)),
          if (_controls == null && _error == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (_controls != null)
            Expanded(
              child: ListView(padding: const EdgeInsets.symmetric(horizontal: 20), children: [
                policySwitch('Students may use the mic', 'studentsCanMic'),
                policySwitch('Students may use the camera', 'studentsCanCamera'),
                policySwitch('Students may share the screen', 'studentsCanShareScreen'),
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  icon: const Icon(Icons.mic_off),
                  label: const Text('Mute everyone'),
                  onPressed: _busy ? null : () => _act(() => widget.api.post('$_base/mute-all'), done: 'Everyone is muted.'),
                ),
                const Divider(height: 28),
                if (people.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No students in the room yet.')),
                for (final p in people)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p['displayName'] as String? ?? 'Student'),
                    subtitle: Text([
                      p['microphone'] == true ? 'mic on' : 'mic off',
                      p['camera'] == true ? 'camera on' : 'camera off',
                      if (p['screenShare'] == true) 'sharing screen',
                    ].join(' · ')),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(
                        tooltip: 'Mute mic',
                        icon: const Icon(Icons.mic_off_outlined),
                        onPressed: _busy || p['microphone'] != true
                            ? null
                            : () => _act(() => widget.api.post('$_base/participants/${p['userId']}/mute', data: {'source': 'MICROPHONE'})),
                      ),
                      IconButton(
                        tooltip: 'Stop camera',
                        icon: const Icon(Icons.videocam_off_outlined),
                        onPressed: _busy || p['camera'] != true
                            ? null
                            : () => _act(() => widget.api.post('$_base/participants/${p['userId']}/mute', data: {'source': 'CAMERA'})),
                      ),
                      if (p['screenShare'] == true)
                        IconButton(
                          tooltip: 'Stop screen share',
                          icon: const Icon(Icons.stop_screen_share_outlined),
                          onPressed: _busy
                              ? null
                              : () => _act(() => widget.api.post('$_base/participants/${p['userId']}/mute', data: {'source': 'SCREEN_SHARE'})),
                        ),
                      IconButton(
                        tooltip: 'Remove from class',
                        icon: Icon(Icons.person_remove_outlined, color: Theme.of(context).colorScheme.error),
                        onPressed: _busy ? null : () => _remove(p),
                      ),
                    ]),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }
}
