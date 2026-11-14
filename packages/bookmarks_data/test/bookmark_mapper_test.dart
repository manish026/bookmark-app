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
