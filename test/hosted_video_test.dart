import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/widgets/hosted_video.dart';

void main() {
  test('links become the player page the website uses', () {
    expect(embedUrl('https://drive.google.com/file/d/1AbC-x_9/view?usp=sharing'), 'https://drive.google.com/file/d/1AbC-x_9/preview');
    expect(embedUrl('https://drive.google.com/open?id=1AbC'), 'https://drive.google.com/file/d/1AbC/preview');
    expect(embedUrl('https://youtu.be/abc-123_X'), 'https://www.youtube.com/embed/abc-123_X');
    expect(embedUrl('https://www.youtube.com/watch?v=abc123'), 'https://www.youtube.com/embed/abc123');
    expect(embedUrl('youtube.com/shorts/xyz'), 'https://www.youtube.com/embed/xyz');
    expect(embedUrl('https://vimeo.com/76979871'), 'https://player.vimeo.com/video/76979871');
    expect(embedUrl('https://example.com/video.mp4'), isNull);
  });
}
