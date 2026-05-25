import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/offline_videos.dart';
import '../core/theme.dart';
import '../widgets/neu.dart';
import '../widgets/offline_video.dart';

/// Every video saved on this phone: play it without internet, or remove it to free space.
class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<OfflineVideos>();
    final videos = store.all;
    const muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);
    if (videos.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('No downloads yet. Open a lesson video or a class recording and tap Download for offline.',
              textAlign: TextAlign.center, style: muted),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        Text('${videos.length} ${videos.length == 1 ? 'video' : 'videos'} · ${formatBytes(store.totalBytes)} on this phone', style: muted),
        const SizedBox(height: 16),
        for (final v in videos) ...[
          NeuBox(
            padding: const EdgeInsets.all(14),
            semanticLabel: v.title,
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => Scaffold(
                appBar: AppBar(title: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
                body: ListView(children: [
                  OfflineAwareVideo(offlineKey: v.key, url: ''),
                  Padding(padding: const EdgeInsets.all(16), child: Text(v.subtitle, style: muted)),
                ]),
              ),
            )),
            child: Row(children: [
              const NeuBox(
                depth: NeuDepth.pressed,
                radius: 12,
                padding: EdgeInsets.all(10),
                child: Icon(Icons.play_arrow, color: AppColors.primaryText),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(v.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 3),
                  Text([if (v.subtitle.isNotEmpty) v.subtitle, formatBytes(v.bytes)].join(' · '), style: muted),
                ]),
              ),
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline, color: AppColors.error),
                onPressed: () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Remove this download?'),
                      content: Text(v.title),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
                      ],
                    ),
                  );
                  if (ok == true) await store.delete(v.key);
                },
              ),
            ]),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}
