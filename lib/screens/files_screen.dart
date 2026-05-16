import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_service.dart';
import '../core/api_client.dart';
import '../core/downloads.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../widgets/async_list.dart';
import '../widgets/neu.dart';

String _size(num bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

/// The caller's own files; tap one to download and open it.
class FilesScreen extends StatelessWidget {
  const FilesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = context.read<AuthService>().api.dio;
    return AsyncBody<List<dynamic>>(
      load: () async => (await api.get('/api/files/mine', queryParameters: {'page': 0})).data['content'] as List,
      isEmpty: (f) => f.isEmpty,
      emptyText: 'No files yet.',
      builder: (context, files, reload) => RefreshIndicator(
        onRefresh: reload,
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          itemCount: files.length,
          separatorBuilder: (_, __) => const SizedBox(height: 16),
          itemBuilder: (context, i) {
            final f = files[i] as Map<String, dynamic>;
            final name = f['filename'] as String? ?? 'file';
            return NeuBox(
              padding: const EdgeInsets.all(14),
              semanticLabel: name,
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                try {
                  final problem = await downloadAndOpen(api, '/api/files/${f['id']}/download', name);
                  if (problem != null) messenger.showSnackBar(SnackBar(content: Text(problem)));
                } catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text(apiErrorMessage(e, 'Could not download the file.'))));
                }
              },
              child: Row(children: [
                NeuBox(
                  depth: NeuDepth.pressed,
                  radius: 12,
                  padding: const EdgeInsets.all(10),
                  child: Icon(_icon(name), color: AppColors.primaryText, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                    const SizedBox(height: 3),
                    Text('${_category(f['category'] as String?)} · ${_size(f['sizeBytes'] as num? ?? 0)} · ${timeAgo(f['uploadedAt'] as String?)}',
                        style: const TextStyle(fontSize: 12, color: AppColors.onSurfaceVariant)),
                  ]),
                ),
                const Icon(Icons.download_outlined, color: AppColors.onSurfaceVariant),
              ]),
            );
          },
        ),
      ),
    );
  }
}

IconData _icon(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  return switch (ext) {
    'pdf' => Icons.picture_as_pdf_outlined,
    'png' || 'jpg' || 'jpeg' || 'gif' || 'webp' => Icons.image_outlined,
    'mp4' || 'webm' || 'mov' => Icons.movie_outlined,
    'zip' || 'rar' || '7z' => Icons.folder_zip_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}

String _category(String? c) {
  if (c == null || c.isEmpty) return 'File';
  final w = c.replaceAll('_', ' ').toLowerCase();
  return w[0].toUpperCase() + w.substring(1);
}
