import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/screens/lesson_screen.dart';

void main() {
  test('YouTube, Vimeo and Drive links open in their own app, files play here', () {
    expect(isHostedVideo('https://www.youtube.com/watch?v=abc'), isTrue);
    expect(isHostedVideo('https://m.youtube.com/watch?v=abc'), isTrue);
    expect(isHostedVideo('https://youtu.be/abc'), isTrue);
    expect(isHostedVideo('https://vimeo.com/123'), isTrue);
    expect(isHostedVideo('https://drive.google.com/file/d/xyz/view'), isTrue);
    expect(isHostedVideo('https://cdn.example.com/lesson1.mp4'), isFalse);
  });

  test('lessons are flattened in order with their module number', () {
    final all = flattenLessons({
      'modules': [
        {'lessons': [{'id': 1}, {'id': 2}]},
        {'lessons': [{'id': 3}]},
      ],
    });
    expect(all.map((e) => e.lesson['id']), [1, 2, 3]);
    expect(all.map((e) => e.module), [1, 1, 2]);
  });
}
