import 'dart:convert';
import 'dart:io';

import 'package:core/core.dart';
import 'package:test/test.dart';

void main() {
  final fixture = (jsonDecode(
    File('test/fixtures/url_normalization.json').readAsStringSync(),
  ) as List<dynamic>).cast<Map<String, dynamic>>();

  test('fixture has at least 30 cases', () {
    expect(fixture.length, greaterThanOrEqualTo(30));
  });

  group('shared fixture', () {
    for (final c in fixture) {
      final input = c['input'] as String;
      final expected = c['expected'] as String?;
      test('${jsonEncode(input)} -> ${jsonEncode(expected)}', () {
        final result = UrlNormalizer.normalize(input);
        if (expected == null) {
          expect(result.failureOrNull, isA<InvalidUrl>());
        } else {
          expect(result.valueOrNull, expected);
        }
      });
    }
  });

  test('normalisation is idempotent for every valid fixture output', () {
    for (final c in fixture) {
      final expected = c['expected'] as String?;
      if (expected == null) continue;
      expect(UrlNormalizer.normalize(expected).valueOrNull, expected);
    }
  });
}
