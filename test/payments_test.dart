import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/core/payments.dart';

void main() {
  test('the UPI link carries payee, amount with paise, currency and note', () {
    const cfg = UpiConfig(upiId: 'institute@okbank', payeeName: 'Saras Institute');
    final link = cfg.link(amount: 4500, currency: 'INR', note: 'Fees STU-1');
    expect(link.scheme, 'upi');
    expect(link.host, 'pay');
    expect(link.queryParameters, {
      'pa': 'institute@okbank',
      'pn': 'Saras Institute',
      'am': '4500.00',
      'cu': 'INR',
      'tn': 'Fees STU-1',
    });
  });
}
