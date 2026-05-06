import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/screens/dashboard_screen.dart';

void main() {
  test('rupees use Indian digit grouping', () {
    expect(formatRupees(0), '₹0');
    expect(formatRupees(999), '₹999');
    expect(formatRupees(4500), '₹4,500');
    expect(formatRupees(125000), '₹1,25,000');
    expect(formatRupees(12345678.6), '₹1,23,45,679');
  });
}
