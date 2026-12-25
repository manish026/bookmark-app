import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The links waiting for one evening's digest.
typedef DigestPlan = ({String owner, bool hindi, List<DigestLink> links});

/// The latest finished digest.
typedef DailyDigest = ({String owner, bool hindi, List<DigestTopic> topics});

/// The name of the digest due at [due]: its local date.
String digestDay(DateTime due) => due.toIso8601String().substring(0, 10);

/// Hands the day's links from the app to the background job, and the finished
/// digest back. `owner` is the session it belongs to, so one account's digest
/// never shows in another.
class DigestStore {
  /// Creates the store.
  const DigestStore();

  static const _planPrefix = 'digest_plan_v1_';
  static const _lastKey = 'digest_last_v1';

  /// The other isolate may have written since this one last read.
  Future<SharedPreferences> get _prefs async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return prefs;
  }

  /// Keeps [plan] for the digest [day], and drops plans older than the day
  /// before, whose notification may still be waiting for a tap.
  Future<void> savePlan(String day, DigestPlan plan) async {
    final prefs = await _prefs;
    final d = DateTime.parse(day);
    final before = digestDay(DateTime(d.year, d.month, d.day - 1));
    for (final key in prefs.getKeys().toList()) {
      if (key.startsWith(_planPrefix) &&
          key.compareTo('$_planPrefix$before') < 0) {
        await prefs.remove(key);
      }
    }
    await prefs.setString(
      '$_planPrefix$day',
      jsonEncode({
        'owner': plan.owner,
        'hindi': plan.hindi,
        'links': [for (final l in plan.links) l.toJson()],
      }),
    );
  }

  /// The plan for [day], or null.
  Future<DigestPlan?> plan(String day) async {
    final json = _decode((await _prefs).getString('$_planPrefix$day'));
    if (json == null) return null;
    return (
      owner: json['owner']! as String,
      hindi: json['hindi']! as bool,
      links: [
        for (final l in json['links']! as List<Object?>)
          DigestLink.fromJson(l! as Map<String, Object?>),
      ],
    );
  }

  /// Forgets the plan for [day].
  Future<void> removePlan(String day) async =>
      (await _prefs).remove('$_planPrefix$day');

  /// Keeps [digest] as the latest.
  Future<void> saveLast(DailyDigest digest) async => (await _prefs).setString(
    _lastKey,
    jsonEncode({
      'owner': digest.owner,
      'hindi': digest.hindi,
      'topics': [for (final t in digest.topics) t.toJson()],
    }),
  );

  /// The latest digest, or null.
  Future<DailyDigest?> last() async {
    final json = _decode((await _prefs).getString(_lastKey));
    if (json == null) return null;
    return (
      owner: json['owner']! as String,
      hindi: json['hindi']! as bool,
      topics: [
        for (final t in json['topics']! as List<Object?>)
          DigestTopic.fromJson(t! as Map<String, Object?>),
      ],
    );
  }

  static Map<String, Object?>? _decode(String? raw) =>
      raw == null ? null : jsonDecode(raw) as Map<String, Object?>;
}
