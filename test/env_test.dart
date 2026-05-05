import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/core/env.dart';

void main() {
  test('website address follows the API address', () {
    expect(websiteFor('https://api.career-x.in'), 'https://career-x.in');
    expect(websiteFor('https://api.1.2.3.4.sslip.io'), 'https://app.1.2.3.4.sslip.io');
    expect(websiteFor('http://10.0.2.2:8080'), 'http://10.0.2.2:8080');
  });
}
