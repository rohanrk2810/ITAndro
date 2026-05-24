import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'env.dart';

/// One video saved on the phone.
class OfflineVideo {
  OfflineVideo({required this.key, required this.title, required this.subtitle, required this.fileName, required this.bytes, required this.savedAt});

  /// `lesson:<id>` or `recording:<liveSessionId>`.
  final String key;
  final String title;
  final String subtitle;
  final String fileName;
  final int bytes;
  final DateTime savedAt;

  Map<String, dynamic> toJson() =>
      {'key': key, 'title': title, 'subtitle': subtitle, 'fileName': fileName, 'bytes': bytes, 'savedAt': savedAt.toIso8601String()};

  factory OfflineVideo.fromJson(Map<String, dynamic> j) => OfflineVideo(
        key: j['key'] as String,
        title: j['title'] as String? ?? '',
        subtitle: j['subtitle'] as String? ?? '',
        fileName: j['fileName'] as String,
        bytes: (j['bytes'] as num?)?.toInt() ?? 0,
        savedAt: DateTime.tryParse(j['savedAt'] as String? ?? '') ?? DateTime.now(),
      );
}

/// Videos downloaded to watch without internet. They live in the app's private storage, so they do not show in
/// the gallery and go away when the app is removed. A list file beside them remembers titles and sizes.
class OfflineVideos extends ChangeNotifier {
  OfflineVideos(this._api);

  /// The signed-in client: it adds the sign-in to our own server's files.
  final Dio _api;

  /// A plain client for files elsewhere, so the sign-in is never sent to another host.
  final _plain = Dio();

  Directory? _dir;
  final Map<String, OfflineVideo> _saved = {};

  /// Downloads under way: key to progress 0..1 (or null while the size is unknown).
  final Map<String, double?> progress = {};
  final Map<String, CancelToken> _cancels = {};

  List<OfflineVideo> get all => _saved.values.toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  int get totalBytes => _saved.values.fold(0, (s, v) => s + v.bytes);

  Future<Directory> _folder() async {
    if (_dir != null) return _dir!;
    final dir = Directory('${(await getApplicationSupportDirectory()).path}/videos');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  File _indexFile(Directory dir) => File('${dir.path}/index.json');

  Future<void> load() async {
    try {
      final index = _indexFile(await _folder());
      if (!await index.exists()) return;
      final list = (jsonDecode(await index.readAsString()) as List).cast<Map<String, dynamic>>();
      _saved
        ..clear()
        ..addEntries(list.map(OfflineVideo.fromJson).map((v) => MapEntry(v.key, v)));
      notifyListeners();
    } catch (_) {
      // A damaged list only means the downloads have to be made again.
    }
  }

  Future<void> _writeIndex() async {
    final dir = await _folder();
    await _indexFile(dir).writeAsString(jsonEncode(_saved.values.map((v) => v.toJson()).toList()));
  }

  /// The saved file for [key], if it is still there.
  Future<File?> fileFor(String key) async {
    final v = _saved[key];
    if (v == null) return null;
    final file = File('${(await _folder()).path}/${v.fileName}');
    return await file.exists() ? file : null;
  }

  bool isSaved(String key) => _saved.containsKey(key);

  /// Downloads [url] (absolute, or a path on our server) and keeps it under [key].
  /// Returns null when done, or a short reason it did not work.
  Future<String?> download(String key, String url, {required String title, String subtitle = ''}) async {
    if (progress.containsKey(key)) return null;
    final dir = await _folder();
    final ours = url.startsWith('/') || url.startsWith(apiBaseUrl);
    final fileName = '${key.replaceAll(':', '_')}.mp4';
    final part = File('${dir.path}/$fileName.part');
    final cancel = CancelToken();
    _cancels[key] = cancel;
    progress[key] = null;
    notifyListeners();
    try {
      await (ours ? _api : _plain).download(
        url,
        part.path,
        cancelToken: cancel,
        onReceiveProgress: (got, total) {
          progress[key] = total > 0 ? got / total : null;
          notifyListeners();
        },
      );
      final file = await part.rename('${dir.path}/$fileName');
      _saved[key] = OfflineVideo(key: key, title: title, subtitle: subtitle, fileName: fileName, bytes: await file.length(), savedAt: DateTime.now());
      await _writeIndex();
      return null;
    } catch (e) {
      if (await part.exists()) await part.delete();
      if (e is DioException && CancelToken.isCancel(e)) return null;
      if (e is FileSystemException) return 'Not enough space on the phone.';
      return 'The download did not finish. Check the internet and try again.';
    } finally {
      progress.remove(key);
      _cancels.remove(key);
      notifyListeners();
    }
  }

  void cancel(String key) => _cancels[key]?.cancel();

  Future<void> delete(String key) async {
    final file = await fileFor(key);
    if (file != null) await file.delete();
    _saved.remove(key);
    await _writeIndex();
    notifyListeners();
  }

  /// Signing out removes every download: they belong to the account that saved them.
  Future<void> deleteAll() async {
    for (final c in _cancels.values) {
      c.cancel();
    }
    final dir = await _folder();
    if (await dir.exists()) await dir.delete(recursive: true);
    _dir = null;
    _saved.clear();
    notifyListeners();
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
