import 'package:metadata/src/text_clean.dart';
import 'package:test/test.dart';

void main() {
  group('cleanText', () {
    test('trims and collapses whitespace', () {
      expect(cleanText('  a \n\t b   c  ', 100), 'a b c');
    });

    test('returns null for null, empty and whitespace-only', () {
      expect(cleanText(null, 100), isNull);
      expect(cleanText('', 100), isNull);
      expect(cleanText(' \n\t ', 100), isNull);
    });

    test('caps length', () {
      expect(cleanText('a' * 500, 300), hasLength(300));
    });

    test('does not split a surrogate pair at the cap', () {
      final result = cleanText('${'a' * 299}\u{1F600}tail', 300)!;
      expect(result, 'a' * 299);
    });
  });

  group('decodeEntities', () {
    test('decodes named, decimal and hex entities', () {
      expect(
        decodeEntities('A &amp; B &lt;3 &#39;x&#39; &#x41;'),
        "A & B <3 'x' A",
      );
    });
  });

  group('absoluteHttpUrl', () {
    final base = Uri.parse('https://example.com/a/b/page.html');

    test('resolves relative references', () {
      expect(
        absoluteHttpUrl('/img/x.png', base),
        'https://example.com/img/x.png',
      );
      expect(absoluteHttpUrl('x.png', base), 'https://example.com/a/b/x.png');
      expect(
        absoluteHttpUrl('//cdn.test/x.png', base),
        'https://cdn.test/x.png',
      );
    });

    test('rejects non-http schemes, empty and over-long values', () {
      expect(absoluteHttpUrl('data:image/png;base64,AAAA', base), isNull);
      expect(absoluteHttpUrl('javascript:alert(1)', base), isNull);
      expect(absoluteHttpUrl('  ', base), isNull);
      expect(absoluteHttpUrl(null, base), isNull);
      expect(absoluteHttpUrl('/${'a' * 3000}', base), isNull);
    });
  });
}
