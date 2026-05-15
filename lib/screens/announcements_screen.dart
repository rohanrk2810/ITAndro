import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

class AnnouncementsScreen extends StatelessWidget {
  const AnnouncementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async {
        final res = await api.get('/api/announcements', queryParameters: {'page': 0, 'size': 30});
        return (res.data['content'] as List).where((a) => a['withdrawn'] != true).toList();
      },
      isEmpty: (items) => items.isEmpty,
      emptyText: 'No announcements.',
      builder: (context, items, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          itemCount: items.length,
          separatorBuilder: (_, __) => const SizedBox(height: 20),
          itemBuilder: (context, i) {
            final a = items[i] as Map<String, dynamic>;
            final category = a['category'] as String?;
            return NeuBox(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (category != null && category.isNotEmpty) ...[
                    NeuLabel(category.replaceAll('_', ' '), color: AppColors.primaryText),
                    const SizedBox(width: 8),
                  ],
                  Text(timeAgo(a['createdAt'] as String?), style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                ]),
                const SizedBox(height: 8),
                Text(a['title'] as String? ?? '', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500)),
                const SizedBox(height: 8),
                SelectableText(a['message'] as String? ?? '', style: const TextStyle(fontSize: 15, height: 1.45)),
              ]),
            );
          },
        ),
      ),
    );
  }
}
