import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/core/offline_videos.dart';

void main() {
  test('sizes read in KB, MB and GB', () {
    expect(formatBytes(500 * 1024), '500 KB');
    expect(formatBytes(15 * 1024 * 1024 + 300 * 1024), '15.3 MB');
    expect(formatBytes(2 * 1024 * 1024 * 1024), '2.00 GB');
  });

  test('a saved video survives the list file', () {
    final v = OfflineVideo(key: 'lesson:7', title: 'Loops', subtitle: 'Java', fileName: 'lesson_7.mp4', bytes: 1234, savedAt: DateTime(2026, 12, 10));
    final back = OfflineVideo.fromJson(v.toJson());
    expect(back.key, 'lesson:7');
    expect(back.title, 'Loops');
    expect(back.bytes, 1234);
    expect(back.savedAt, DateTime(2026, 12, 10));
  });
}
