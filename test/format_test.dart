import 'package:flutter_test/flutter_test.dart';
import 'package:itilms_mobile/core/format.dart';

void main() {
  test('rupees use Indian digit grouping', () {
    expect(formatRupees(0), '₹0');
    expect(formatRupees(999), '₹999');
    expect(formatRupees(4500), '₹4,500');
    expect(formatRupees(125000), '₹1,25,000');
    expect(formatRupees(12345678.6), '₹1,23,45,679');
  });

  test('dates and times read the way people say them', () {
    final now = DateTime(2026, 12, 10, 9);
    expect(dayLabel('2026-12-10', now: now), 'Today');
    expect(dayLabel('2026-12-11', now: now), 'Tomorrow');
    expect(dayLabel('2026-12-09', now: now), 'Yesterday');
    expect(dayLabel('2026-12-12', now: now), 'Sat 12 Dec');
    expect(clock12('18:00:00'), '6:00 PM');
    expect(clock12('00:30'), '12:30 AM');
    expect(clock12('12:05'), '12:05 PM');
  });

  test('times read as how long ago', () {
    final now = DateTime(2026, 12, 10, 15);
    expect(timeAgo(DateTime(2026, 12, 10, 14, 59, 30).toIso8601String(), now: now), 'Just now');
    expect(timeAgo(DateTime(2026, 12, 10, 14, 40).toIso8601String(), now: now), '20 min ago');
    expect(timeAgo(DateTime(2026, 12, 10, 12).toIso8601String(), now: now), '3 hours ago');
    expect(timeAgo(DateTime(2026, 12, 9, 20).toIso8601String(), now: now), 'Yesterday');
    expect(timeAgo(null), '');
  });
}
