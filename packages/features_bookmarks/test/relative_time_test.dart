import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Local times: "Yesterday" is a calendar day in the device's zone.
  final now = DateTime(2026, 11, 14, 15, 30);

  String r(DateTime then) => relativeTime(now, then);
  String ago(Duration d) => r(now.subtract(d));

  test('under a minute is Just now', () {
    expect(ago(Duration.zero), 'Just now');
    expect(ago(const Duration(seconds: 59)), 'Just now');
  });

  test('a time in the future (clock skew) is Just now', () {
    expect(r(now.add(const Duration(minutes: 5))), 'Just now');
  });

  test('minutes, singular and plural', () {
    expect(ago(const Duration(minutes: 1)), '1 minute ago');
    expect(ago(const Duration(minutes: 59)), '59 minutes ago');
  });

  test('hours on the same day, singular and plural', () {
    expect(ago(const Duration(hours: 1)), '1 hour ago');
    expect(ago(const Duration(hours: 4)), '4 hours ago');
  });

  test('earlier today stays in hours even past midnight boundaries', () {
    final late = DateTime(2026, 11, 14, 23, 50);
    expect(relativeTime(late, DateTime(2026, 11, 14, 0, 10)), '23 hours ago');
  });

  test('the previous calendar day is Yesterday, even under 24 hours', () {
    final early = DateTime(2026, 11, 14, 0, 30);
    expect(relativeTime(early, DateTime(2026, 11, 13, 23, 0)), 'Yesterday');
    expect(r(DateTime(2026, 11, 13, 1)), 'Yesterday');
  });

  test('2 to 6 calendar days ago', () {
    expect(r(DateTime(2026, 11, 12, 18)), '2 days ago');
    expect(r(DateTime(2026, 11, 11, 9)), '3 days ago');
    expect(r(DateTime(2026, 11, 8, 23, 59)), '6 days ago');
  });

  test('a week or more shows the date, with the year only when it differs', () {
    expect(r(DateTime(2026, 11, 7, 12)), '7 Nov');
    expect(r(DateTime(2026, 1, 2)), '2 Jan');
    expect(r(DateTime(2025, 12, 31)), '31 Dec 2025');
  });

  test('UTC inputs are compared in local time', () {
    final utcNow = now.toUtc();
    expect(
      relativeTime(utcNow, now.subtract(const Duration(hours: 2)).toUtc()),
      '2 hours ago',
    );
  });
}
