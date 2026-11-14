import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('Bookmark favourites and tags', () {
    test('default to not favourite and no tags', () {
      final b = bookmark('https://a.com/');
      expect(b.isFavorite, isFalse);
      expect(b.tags, isEmpty);
    });

    test('tags are unmodifiable and copied from the given list', () {
      final source = ['a', 'b'];
      final b = bookmark('https://a.com/').copyWith(tags: source);
      source.add('c');
      expect(b.tags, ['a', 'b']);
      expect(() => b.tags.add('x'), throwsUnsupportedError);
      expect(() => bookmark('https://a.com/').tags.add('x'), throwsA(anything));
    });

    test('copyWith changes isFavorite, tags and status, keeps the rest', () {
      final b = bookmark('https://a.com/', title: 'T');
      final c = b.copyWith(
        isFavorite: true,
        tags: ['x'],
        status: BookmarkStatus.archived,
      );
      expect(c.isFavorite, isTrue);
      expect(c.tags, ['x']);
      expect(c.status, BookmarkStatus.archived);
      expect(c.title, 'T');
      expect(c.createdAt, b.createdAt);
      expect(c.id, b.id);
      final d = c.copyWith(title: 'U');
      expect(d.isFavorite, isTrue);
      expect(d.tags, ['x']);
      expect(c.copyWith(tags: const []).tags, isEmpty);
      expect(c.copyWith(isFavorite: false).isFavorite, isFalse);
    });

    test('equality and hashCode include isFavorite and tags', () {
      final b = bookmark('https://a.com/');
      expect(b.copyWith(tags: ['a', 'b']), b.copyWith(tags: ['a', 'b']));
      expect(
        b.copyWith(tags: ['a', 'b']).hashCode,
        b.copyWith(tags: ['a', 'b']).hashCode,
      );
      expect(b.copyWith(tags: ['a', 'b']), isNot(b.copyWith(tags: ['b', 'a'])));
      expect(b.copyWith(tags: ['a']), isNot(b));
      expect(b.copyWith(isFavorite: true), isNot(b));
      expect(b.copyWith(isFavorite: false), b);
      expect(b.copyWith(isFavorite: false).hashCode, b.hashCode);
    });

    test('schema version stays 1', () {
      expect(Bookmark.currentSchemaVersion, 1);
    });
  });
}
