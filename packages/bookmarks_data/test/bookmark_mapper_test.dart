import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final created = DateTime.utc(2026, 11, 14, 10);
  final updated = DateTime.utc(2026, 11, 14, 11);
  final fallback = DateTime.utc(2000);

  final full = Bookmark(
    id: 'abc',
    url: 'https://youtu.be/x?utm_source=a',
    normalizedUrl: 'https://youtu.be/x',
    source: BookmarkSource.youtube,
    title: 'T',
    description: 'D',
    imageUrl: 'https://img/x.png',
    siteName: 'YouTube',
    metadataStatus: MetadataStatus.partial,
    metadataAttempts: 2,
    status: BookmarkStatus.read,
    createdAt: created,
    updatedAt: updated,
    savedFrom: SavedFrom.share,
  );

  group('BookmarkMapper.toMap', () {
    test('writes the exact schema', () {
      final map = BookmarkMapper.toMap(full);
      expect(map, {
        'url': 'https://youtu.be/x?utm_source=a',
        'normalizedUrl': 'https://youtu.be/x',
        'source': 'youtube',
        'title': 'T',
        'description': 'D',
        'imageUrl': 'https://img/x.png',
        'siteName': 'YouTube',
        'metadataStatus': 'partial',
        'metadataAttempts': 2,
        'status': 'read',
        'createdAt': Timestamp.fromDate(created),
        'updatedAt': Timestamp.fromDate(updated),
        'savedFrom': 'share',
        'schemaVersion': 1,
      });
    });

    test('omits null optional fields', () {
      final map = BookmarkMapper.toMap(
        Bookmark(
          id: 'i',
          url: 'u',
          normalizedUrl: 'u',
          source: BookmarkSource.web,
          metadataStatus: MetadataStatus.pending,
          status: BookmarkStatus.unread,
          createdAt: created,
          updatedAt: updated,
          savedFrom: SavedFrom.add,
        ),
      );
      expect(map.containsKey('title'), isFalse);
      expect(map.containsKey('description'), isFalse);
      expect(map.containsKey('imageUrl'), isFalse);
      expect(map.containsKey('siteName'), isFalse);
      expect(map['metadataAttempts'], 0);
      // Not favourite and no tags are omitted too.
      expect(map.containsKey('isFavorite'), isFalse);
      expect(map.containsKey('tags'), isFalse);
    });

    test('writes isFavorite only when true and tags only when non-empty', () {
      final map = BookmarkMapper.toMap(
        full.copyWith(isFavorite: true, tags: ['b', 'a']),
      );
      expect(map['isFavorite'], isTrue);
      expect(map['tags'], ['b', 'a']);
      expect(map['status'], 'read');
      final cleared = BookmarkMapper.toMap(
        full.copyWith(isFavorite: false, tags: const []),
      );
      expect(cleared.containsKey('isFavorite'), isFalse);
      expect(cleared.containsKey('tags'), isFalse);
    });

    test('archived status is written by name', () {
      expect(
        BookmarkMapper.toMap(
          full.copyWith(status: BookmarkStatus.archived),
        )['status'],
        'archived',
      );
    });
  });

  group('BookmarkMapper.fromMap', () {
    test('round trips a full bookmark', () {
      final back = BookmarkMapper.fromMap(
        'abc',
        BookmarkMapper.toMap(full),
        fallbackNow: fallback,
      );
      expect(back, full);
      final tagged = full.copyWith(
        isFavorite: true,
        tags: ['work', 'read later'],
        status: BookmarkStatus.archived,
      );
      expect(
        BookmarkMapper.fromMap(
          'abc',
          BookmarkMapper.toMap(tagged),
          fallbackNow: fallback,
        ),
        tagged,
      );
    });

    test('missing isFavorite and tags default to false and empty', () {
      final b = BookmarkMapper.fromMap('i', {
        'url': 'u',
      }, fallbackNow: fallback)!;
      expect(b.isFavorite, isFalse);
      expect(b.tags, isEmpty);
    });

    test('garbage isFavorite and tags fall back to defaults', () {
      for (final garbage in <Object?>[
        null,
        1,
        'true',
        0,
        <String>[],
        {'a': 1},
      ]) {
        final b = BookmarkMapper.fromMap('i', {
          'url': 'u',
          'isFavorite': garbage,
          'tags': garbage,
        }, fallbackNow: fallback)!;
        expect(b.isFavorite, isFalse, reason: '$garbage');
        expect(b.tags, isEmpty, reason: '$garbage');
      }
    });

    test('non-string tag elements are dropped, strings kept in order', () {
      final b = BookmarkMapper.fromMap('i', {
        'url': 'u',
        'tags': [
          'a',
          1,
          null,
          'b',
          true,
          <String>['c'],
          'a',
        ],
      }, fallbackNow: fallback)!;
      expect(b.tags, ['a', 'b', 'a']);
      expect(() => b.tags.add('x'), throwsUnsupportedError);
    });

    test('tolerates missing optional fields and defaults', () {
      final b = BookmarkMapper.fromMap('id1', {
        'url': 'https://a.com',
        'createdAt': Timestamp.fromDate(created),
      }, fallbackNow: fallback)!;
      expect(b.id, 'id1');
      expect(b.normalizedUrl, 'https://a.com');
      expect(b.source, BookmarkSource.web);
      expect(b.metadataStatus, MetadataStatus.pending);
      expect(b.metadataAttempts, 0);
      expect(b.status, BookmarkStatus.unread);
      expect(b.createdAt, created);
      expect(b.updatedAt, created);
      expect(b.schemaVersion, 1);
      expect(b.title, isNull);
    });

    test('unknown enum values fall back safely', () {
      final b = BookmarkMapper.fromMap('i', {
        'url': 'u',
        'normalizedUrl': 'u',
        'source': 'tiktok',
        'metadataStatus': 'quantum',
        'status': 'frozen',
        'savedFrom': 'carrier-pigeon',
        'schemaVersion': 9,
        'someNewField': {'a': 1},
      }, fallbackNow: fallback)!;
      expect(b.source, BookmarkSource.web);
      expect(b.metadataStatus, MetadataStatus.pending);
      expect(b.status, BookmarkStatus.unread);
      expect(b.schemaVersion, 9);
    });

    test('wrong-typed fields are ignored, not thrown', () {
      final b = BookmarkMapper.fromMap('i', {
        'url': 'u',
        'title': 5,
        'metadataAttempts': 'many',
        'createdAt': 'yesterday',
      }, fallbackNow: fallback)!;
      expect(b.title, isNull);
      expect(b.metadataAttempts, 0);
      expect(b.createdAt, fallback);
    });

    test('missing url yields null', () {
      expect(BookmarkMapper.fromMap('i', {'title': 't'}), isNull);
    });

    test('pending server timestamps (null) use the fallback', () {
      final b = BookmarkMapper.fromMap('i', {
        'url': 'u',
        'createdAt': null,
        'updatedAt': null,
      }, fallbackNow: fallback)!;
      expect(b.createdAt, fallback);
      expect(b.updatedAt, fallback);
    });
  });
}
