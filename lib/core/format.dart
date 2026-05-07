import 'package:flutter/material.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Today", "Tomorrow", "Yesterday" or "Fri 12 Dec" for the API's ISO date (yyyy-MM-dd). Unparseable input comes back as is.
String dayLabel(String? isoDate, {DateTime? now}) {
  final d = isoDate == null ? null : DateTime.tryParse(isoDate);
  if (d == null) return isoDate ?? '';
  final diff = DateUtils.dateOnly(d).difference(DateUtils.dateOnly(now ?? DateTime.now())).inDays;
  return switch (diff) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => 'Yesterday',
    _ => '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}',
  };
}

/// "6:00 PM" from the API's HH:mm or HH:mm:ss. Unparseable input comes back as is.
String clock12(String? time) {
  final parts = (time ?? '').split(':');
  final h = parts.length >= 2 ? int.tryParse(parts[0]) : null;
  if (h == null) return time ?? '';
  return '${h % 12 == 0 ? 12 : h % 12}:${parts[1]} ${h < 12 ? 'AM' : 'PM'}';
}

/// ₹ with Indian digit grouping and no paise: 4500 → ₹4,500, 125000 → ₹1,25,000.
String formatRupees(num amount) {
  final digits = amount.round().abs().toString();
  var out = digits;
  if (digits.length > 3) {
    final head = digits.substring(0, digits.length - 3);
    final tail = digits.substring(digits.length - 3);
    final groups = <String>[];
    for (var i = head.length; i > 0; i -= 2) {
      groups.insert(0, head.substring(i - 2 < 0 ? 0 : i - 2, i));
    }
    out = '${groups.join(',')},$tail';
  }
  return '${amount < 0 ? '-' : ''}₹$out';
}
