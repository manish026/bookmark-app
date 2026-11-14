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

  test('every valid row carries a 64-char hex id; invalid rows none', () {
    for (final c in fixture) {
      final id = c['id'] as String?;
      if (c['expected'] == null) {
        expect(id, isNull, reason: c['input'] as String);
      } else {
        expect(
          id,
          matches(RegExp(r'^[0-9a-f]{64}$')),
          reason: c['input'] as String,
        );
      }
    }
  });

  test('valid output is ASCII-only and at most 2048 code units', () {
    for (final c in fixture) {
      final expected = c['expected'] as String?;
      if (expected == null) continue;
      expect(expected.length, lessThanOrEqualTo(UrlNormalizer.maxLength));
      expect(expected.codeUnits.every((u) => u > 0x20 && u < 0x7f), isTrue);
    }
  });

  test('length limit is 2048 for raw and normalised URL', () {
    const base = 'https://example.com/';
    expect(UrlNormalizer.maxLength, 2048);
    expect(UrlNormalizer.normalize(base + 'a' * 2028).isOk, isTrue);
    expect(
      UrlNormalizer.normalize(base + 'a' * 2029).failureOrNull,
      isA<InvalidUrl>(),
    );
    expect(
      UrlNormalizer.normalize(base + '\u00e9' * 339).failureOrNull,
      isA<InvalidUrl>(),
    );
  });

  test('normalisation is idempotent for every valid fixture output', () {
    for (final c in fixture) {
      final expected = c['expected'] as String?;
      if (expected == null) continue;
      expect(UrlNormalizer.normalize(expected).valueOrNull, expected);
    }
  });

  test('normalising the raw input twice equals once for every fixture row', () {
    for (final c in fixture) {
      final once = UrlNormalizer.normalize(c['input'] as String);
      if (once.valueOrNull == null) {
        expect(c['expected'], isNull, reason: c['input'] as String);
        continue;
      }
      expect(
        UrlNormalizer.normalize(once.valueOrNull!).valueOrNull,
        once.valueOrNull,
        reason: c['input'] as String,
      );
    }
  });

  test('all trailing slashes go, a lone slash stays; extra colons invalid', () {
    expect(UrlNormalizer.normalize('https://a/x//').valueOrNull, 'https://a/x');
    expect(UrlNormalizer.normalize('https://a///').valueOrNull, 'https://a/');
    expect(
      UrlNormalizer.normalize('http://\u00e9::/x').failureOrNull,
      isA<InvalidUrl>(),
    );
    expect(
      UrlNormalizer.normalize('https://a:1:2/x').failureOrNull,
      isA<InvalidUrl>(),
    );
  });
}
