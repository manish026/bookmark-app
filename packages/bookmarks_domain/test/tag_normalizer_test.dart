import 'dart:math';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:test/test.dart';

void main() {
  group('TagNormalizer.normalize', () {
    const table = <String, String?>{
      'Flutter': 'flutter',
      '  Flutter  ': 'flutter',
      '#Flutter': 'flutter',
      '##flutter': '#flutter',
      '# flutter': 'flutter',
      '  #  Deep   Work  ': 'deep work',
      'deep\t\nwork': 'deep work',
      'a,b': 'a b',
      'a , b': 'a b',
      ',a,': 'a',
      ',': null,
      '': null,
      '   ': null,
      '#': null,
      '# ': null,
      'flutter#dev': 'flutter#dev',
      'ÉCOLE': 'école',
      'ΣΟΦΙΑ': 'σοφια',
      'Straße': 'straße',
      '日本語': '日本語',
      '🔥 Hot': '🔥 hot',
      'a 　b': 'a b',
    };
    for (final entry in table.entries) {
      test('${_show(entry.key)} -> ${entry.value}', () {
        expect(TagNormalizer.normalize(entry.key), entry.value);
      });
    }

    test('accepts exactly maxLength, rejects one more', () {
      expect(TagNormalizer.maxLength, 40);
      final ok = 'a' * 40;
      expect(TagNormalizer.normalize(ok), ok);
      expect(TagNormalizer.normalize('a' * 41), isNull);
      // Length is checked after trimming and stripping '#'.
      expect(TagNormalizer.normalize('  #$ok  '), ok);
      // Measured in UTF-16 code units, like the security rules.
      expect(TagNormalizer.normalize('😀' * 20), '😀' * 20);
      expect(TagNormalizer.normalize('😀' * 21), isNull);
    });

    test('length is checked after lowercasing', () {
      for (final raw in ['İ' * 40, 'Σ' * 40, 'ẞ' * 40, 'İ' * 41]) {
        final lower = raw.toLowerCase();
        expect(
          TagNormalizer.normalize(raw),
          lower.length > 40 ? isNull : lower,
          reason: raw,
        );
      }
    });

    test('property: output is null or a fixed point with the invariants', () {
      final random = Random(42);
      const alphabet = 'aZ#, \t\n éÉ日🔥-_.İΣ';
      final runes = alphabet.runes.toList();
      for (var i = 0; i < 3000; i++) {
        final length = random.nextInt(50);
        final raw = String.fromCharCodes([
          for (var j = 0; j < length; j++) runes[random.nextInt(runes.length)],
        ]);
        final out = TagNormalizer.normalize(raw);
        if (out == null) continue;
        expect(out, isNotEmpty, reason: _show(raw));
        expect(out.length, lessThanOrEqualTo(40), reason: _show(raw));
        expect(out, isNot(contains(',')), reason: _show(raw));
        expect(out, out.trim(), reason: _show(raw));
        expect(out, isNot(contains(RegExp(r'\s\s'))), reason: _show(raw));
        expect(out, isNot(contains(RegExp(r'[\t\n ]'))), reason: _show(raw));
        expect(out, out.toLowerCase(), reason: _show(raw));
        // A fixed point, except that only ONE leading '#' is stripped per
        // pass ('##a' -> '#a' -> 'a').
        if (!out.startsWith('#')) {
          expect(TagNormalizer.normalize(out), out, reason: _show(raw));
        }
      }
    });
  });

  group('TagNormalizer.normalizeAll', () {
    test('normalises, drops invalid, dedupes keeping first occurrence', () {
      expect(
        TagNormalizer.normalizeAll([
          'Work',
          '',
          '#work',
          ' Read Later ',
          'a' * 41,
          'read  later',
          'Ideas',
        ]),
        ['work', 'read later', 'ideas'],
      );
    });

    test('caps at maxTags after dedupe', () {
      expect(TagNormalizer.maxTags, 20);
      final raw = [for (var i = 0; i < 30; i++) 'T$i', 't0', 't1'];
      final out = TagNormalizer.normalizeAll(raw);
      expect(out, [for (var i = 0; i < 20; i++) 't$i']);
      final dupesFirst = [
        for (var i = 0; i < 10; i++) 'dup',
        for (var i = 0; i < 25; i++) 'x$i',
      ];
      expect(TagNormalizer.normalizeAll(dupesFirst), [
        'dup',
        for (var i = 0; i < 19; i++) 'x$i',
      ]);
    });

    test('empty input gives an empty list', () {
      expect(TagNormalizer.normalizeAll(const []), isEmpty);
      expect(TagNormalizer.normalizeAll(const ['', ' ', '#']), isEmpty);
    });

    test('property: unique, valid, capped, idempotent, order-preserving', () {
      final random = Random(7);
      const pool = ['A', 'a', '#a', 'b', ' B ', 'c,d', 'c d', '', 'é', 'É'];
      for (var i = 0; i < 1000; i++) {
        final raw = [
          for (var j = 0; j < random.nextInt(40); j++)
            random.nextBool()
                ? pool[random.nextInt(pool.length)]
                : 'tag${random.nextInt(30)}',
        ];
        final out = TagNormalizer.normalizeAll(raw);
        expect(out.length, lessThanOrEqualTo(20));
        expect(out.toSet().length, out.length);
        expect(out.every((t) => TagNormalizer.normalize(t) == t), isTrue);
        expect(TagNormalizer.normalizeAll(out), out);
        // Same order as the first occurrences in the input.
        final firsts = <String>[];
        for (final r in raw) {
          final n = TagNormalizer.normalize(r);
          if (n != null && !firsts.contains(n)) firsts.add(n);
        }
        expect(out, firsts.take(20).toList());
      }
    });
  });
}

String _show(String s) => s.runes
    .map(
      (r) => r < 0x20 || r == 0xa0
          ? '\\u{${r.toRadixString(16)}}'
          : String.fromCharCode(r),
    )
    .join();
