import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

/// Bell for the app bar: shows the unread count, refreshed every minute and after the list is closed.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  int _unread = 0;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final res = await context.read<AuthService>().api.dio.get('/api/notifications/unread-count');
      final n = ((res.data as Map)['unread'] as num).toInt();
      if (mounted && n != _unread) setState(() => _unread = n);
    } catch (_) {
      // The badge is a nicety: a failed poll leaves the last count in place.
    }
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Notifications',
      icon: Badge(
        isLabelVisible: _unread > 0,
        label: Text(_unread > 99 ? '99+' : '$_unread'),
        child: const Icon(Icons.notifications_outlined),
      ),
      onPressed: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const NotificationsScreen()));
        _refresh();
      },
    );
  }
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  Key _refresh = UniqueKey();
  bool _unreadOnly = false;

  Future<void> _markAll() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await context.read<AuthService>().api.dio.put('/api/notifications/read-all');
      if (mounted) setState(() => _refresh = UniqueKey());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e))));
    }
  }

  Future<void> _markRead(Map<String, dynamic> n) async {
    try {
      await context.read<AuthService>().api.dio.put('/api/notifications/${n['id']}/read');
      if (mounted) setState(() => n['read'] = true);
    } catch (_) {
      // Stays unread; the next open tries again.
    }
  }

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [TextButton(onPressed: _markAll, child: const Text('Mark all read'))],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: NeuBox(
            depth: NeuDepth.pressed,
            radius: 24,
            padding: const EdgeInsets.all(4),
            child: Row(children: [
              for (final (unread, label) in const [(false, 'All'), (true, 'Unread')])
                Expanded(
                  child: NeuBox(
                    depth: _unreadOnly == unread ? NeuDepth.raised : NeuDepth.flat,
                    radius: 20,
                    distance: 3,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    semanticLabel: label,
                    onTap: () => setState(() {
                      _unreadOnly = unread;
                      _refresh = UniqueKey();
                    }),
                    child: Center(
                      child: Text(label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            color: _unreadOnly == unread ? AppColors.primaryText : AppColors.onSurfaceVariant,
                          )),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        Expanded(
          child: AsyncBody<List<Map<String, dynamic>>>(
            key: _refresh,
            load: () async =>
                ((await api.get('/api/notifications', queryParameters: {'unreadOnly': _unreadOnly, 'size': 50})).data['content'] as List)
                    .cast<Map<String, dynamic>>(),
            isEmpty: (n) => n.isEmpty,
            emptyText: _unreadOnly ? 'No unread notifications.' : 'No notifications.',
            builder: (context, items, reload) => RefreshIndicator(
              onRefresh: reload,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 16),
                itemBuilder: (context, i) {
                  final n = items[i];
                  final unread = n['read'] != true;
                  return NeuBox(
                    depth: unread ? NeuDepth.raised : NeuDepth.pressed,
                    radius: 16,
                    padding: const EdgeInsets.all(16),
                    onTap: unread ? () => _markRead(n) : null,
                    semanticLabel: unread ? 'Unread: ${n['title']}' : null,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Container(
                        margin: const EdgeInsets.only(top: 6, right: 12),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: unread ? AppColors.primary : Colors.transparent, shape: BoxShape.circle),
                      ),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(n['title'] as String? ?? '',
                              style: TextStyle(fontSize: 15, fontWeight: unread ? FontWeight.w700 : FontWeight.w500)),
                          if ((n['message'] as String? ?? '').isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(n['message'] as String, style: const TextStyle(fontSize: 14, height: 1.35, color: AppColors.onSurfaceVariant)),
                          ],
                          const SizedBox(height: 6),
                          Text(timeAgo(n['createdAt'] as String?), style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                        ]),
                      ),
                    ]),
                  );
                },
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
