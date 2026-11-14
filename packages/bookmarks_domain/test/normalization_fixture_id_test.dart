import 'dart:convert';
import 'dart:io';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

/// Runs the shared normalisation fixture (also run by the Swift
/// `UrlNormalizerTests`) through [bookmarkIdFor]: the `id` field was computed
/// with `shasum -a 256`, independently of both implementations.
void main() {
  final fixture = (jsonDecode(
    File('../core/test/fixtures/url_normalization.json').readAsStringSync(),
  ) as List<dynamic>).cast<Map<String, dynamic>>();

  test('fixture has id rows', () {
    expect(fixture.where((c) => c['id'] != null).length, greaterThan(40));
  });

  for (final c in fixture) {
    final expected = c['expected'] as String?;
    if (expected == null) continue;
    final input = c['input'] as String;
    test('id of ${_short(input)}', () {
      final normalized = UrlNormalizer.normalize(input).valueOrNull;
      expect(normalized, expected);
      expect(bookmarkIdFor(normalized!), c['id']);
    });
  }
}

String _short(String s) {
  final json = jsonEncode(s);
  return json.length > 80 ? '${json.substring(0, 77)}...' : json;
}
