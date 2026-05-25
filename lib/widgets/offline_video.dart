import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/offline_videos.dart';
import '../core/theme.dart';
import '../screens/lesson_screen.dart';
import 'neu.dart';

/// Plays the downloaded copy when there is one, else streams [url].
class OfflineAwareVideo extends StatelessWidget {
  const OfflineAwareVideo({super.key, required this.offlineKey, required this.url, this.completed = false, this.onProgress});

  final String offlineKey;
  final String url;
  final bool completed;
  final VideoProgressSaver? onProgress;

  @override
  Widget build(BuildContext context) {
    final store = context.read<OfflineVideos>();
    return FutureBuilder<File?>(
      future: store.fileFor(offlineKey),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const AspectRatio(aspectRatio: 16 / 9, child: ColoredBox(color: Colors.black));
        }
        final file = snap.data;
        return NetworkVideoBox(
          key: ValueKey(file?.path ?? url),
          url: url,
          localFile: file,
          completed: completed,
          onProgress: onProgress,
        );
      },
    );
  }
}

/// Download for offline, the progress while it runs, or what is saved with a way to remove it.
class DownloadVideoButton extends StatelessWidget {
  const DownloadVideoButton({super.key, required this.offlineKey, required this.url, required this.title, this.subtitle = ''});

  final String offlineKey;
  final String url;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<OfflineVideos>();
    const muted = TextStyle(fontSize: 13, color: AppColors.onSurfaceVariant);
    if (store.progress.containsKey(offlineKey)) {
      final p = store.progress[offlineKey];
      return Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p == null ? 'Downloading...' : 'Downloading ${(p * 100).round()}%', style: muted),
            const SizedBox(height: 6),
            NeuProgress(value: p ?? 0, height: 8),
          ]),
        ),
        TextButton(onPressed: () => store.cancel(offlineKey), child: const Text('Cancel')),
      ]);
    }
    if (store.isSaved(offlineKey)) {
      final v = store.all.firstWhere((v) => v.key == offlineKey);
      return Row(children: [
        const Icon(Icons.download_done, size: 20, color: Color(0xFF2E7D32)),
        const SizedBox(width: 8),
        Expanded(child: Text('Saved for offline · ${formatBytes(v.bytes)}', style: muted)),
        TextButton(
          onPressed: () => store.delete(offlineKey),
          style: TextButton.styleFrom(foregroundColor: AppColors.error),
          child: const Text('Remove'),
        ),
      ]);
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: NeuButton(
        icon: Icons.download_outlined,
        label: 'Download for offline',
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          final problem = await store.download(offlineKey, url, title: title, subtitle: subtitle);
          messenger.showSnackBar(SnackBar(content: Text(problem ?? (store.isSaved(offlineKey) ? 'Saved. It plays without internet now.' : 'Download stopped.'))));
        },
      ),
    );
  }
}
