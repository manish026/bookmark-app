const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// How long ago [then] was, seen at [now], in the device's local time:
/// 'Just now' (under a minute, or in the future), 'N minutes ago' (under an
/// hour), 'N hours ago' (earlier the same day), 'Yesterday' (the previous
/// calendar day), 'N days ago' (up to 6 days), else the date ('7 Nov', with
/// the year when it is not the current one).
String relativeTime(DateTime now, DateTime then) {
  final n = now.toLocal();
  final t = then.toLocal();
  final diff = n.difference(t);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inHours < 1) return _plural(diff.inMinutes, 'minute');
  // Whole calendar days between the two dates, immune to DST shifts.
  final days = DateTime.utc(
    n.year,
    n.month,
    n.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;
  if (days == 0) return _plural(diff.inHours, 'hour');
  if (days == 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  final date = '${t.day} ${_months[t.month - 1]}';
  return t.year == n.year ? date : '$date ${t.year}';
}

String _plural(int count, String unit) =>
    count == 1 ? '1 $unit ago' : '$count ${unit}s ago';
