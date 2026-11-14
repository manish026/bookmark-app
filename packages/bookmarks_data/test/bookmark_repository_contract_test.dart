import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Bookmark _bm(
  String id, {
  required DateTime createdAt,
  String? title,
  String? description,
  MetadataStatus status = MetadataStatus.pending,
  int attempts = 0,
}) => Bookmark(
  id: id,
  url: 'https://example.com/$id',
  normalizedUrl: 'https://example.com/$id',
  source: BookmarkSource.web,
  title: title,
  description: description,
  metadataStatus: status,
  metadataAttempts: attempts,
  status: BookmarkStatus.unread,
  createdAt: createdAt,
  updatedAt: createdAt,
  savedFrom: SavedFrom.add,
);

/// Builds a fresh, empty repository; [clock] drives its `now`.
typedef _Factory = BookmarkRepository Function(DateTime Function() clock);

/// FakeFirebaseFirestore does not implement waitForPendingWrites; its writes
/// are applied immediately, so "flushed" is a no-op.
class _FlushedFake extends FakeFirebaseFirestore {
  @override
  Future<void> waitForPendingWrites() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final t0 = DateTime.utc(2026, 11, 14, 10);

  final implementations = <String, _Factory>{
    'LocalBookmarkRepository': (clock) {
      SharedPreferences.setMockInitialValues({});
      return LocalBookmarkRepository(now: clock);
    },
    'FirestoreBookmarkRepository': (clock) =>
        FirestoreBookmarkRepository(_FlushedFake(), 'u1', now: clock),
  };

  for (final entry in implementations.entries) {
    group('BookmarkRepository contract: ${entry.key}', () {
      late DateTime clock;
      late BookmarkRepository repo;

      setUp(() {
        clock = DateTime.utc(2026, 11, 14, 12);
        repo = entry.value(() => clock);
      });

      Future<List<Bookmark>> all() async {
        final items = <Bookmark>[];
        Object? cursor;
        var guard = 0;
        do {
          final page = (await repo.fetchPage(
            cursor: cursor,
            limit: 3,
          )).valueOrNull!;
          items.addAll(page.items);
          cursor = page.nextCursor;
        } while (cursor != null && ++guard < 50);
        return items;
      }

      test('upsert creates and returns the bookmark', () async {
        final b = _bm('a', createdAt: t0, title: 'T');
        expect((await repo.upsert(b)).valueOrNull, b);
        expect(await all(), [b]);
      });

      test('upsert on an existing id keeps createdAt and filled fields, '
          'bumps updatedAt', () async {
        await repo.upsert(_bm('a', createdAt: t0, title: 'Filled'));
        clock = DateTime.utc(2026, 11, 15);
        final stored = (await repo.upsert(
          _bm('a', createdAt: clock, title: 'New'),
        )).valueOrNull!;
        expect(stored.createdAt, t0);
        expect(stored.title, 'Filled');
        expect(stored.updatedAt, clock);
        final items = await all();
        expect(items, hasLength(1));
        expect(items.single.createdAt, t0);
        expect(items.single.title, 'Filled');
        expect(items.single.updatedAt, clock);
      });

      test('applyMetadata fills nulls only and sets status/attempts', () async {
        await repo.upsert(_bm('a', createdAt: t0, title: 'Keep'));
        expect(
          (await repo.applyMetadata(
            id: 'a',
            patch: const MetadataPatch(
              status: MetadataStatus.complete,
              attempts: 1,
              title: 'Overwrite?',
              description: 'Desc',
              imageUrl: 'https://img',
              siteName: 'Site',
            ),
          )).isOk,
          isTrue,
        );
        await repo.applyMetadata(
          id: 'a',
          patch: const MetadataPatch(
            status: MetadataStatus.complete,
            attempts: 2,
            description: 'Other',
          ),
        );
        final b = (await all()).single;
        expect(b.title, 'Keep');
        expect(b.description, 'Desc');
        expect(b.imageUrl, 'https://img');
        expect(b.siteName, 'Site');
        expect(b.metadataStatus, MetadataStatus.complete);
        expect(b.metadataAttempts, 2);
        expect(b.createdAt, t0);
      });

      test('applyMetadata on a missing id is NotFound', () async {
        final r = await repo.applyMetadata(
          id: 'ghost',
          patch: const MetadataPatch(
            status: MetadataStatus.failed,
            attempts: 3,
          ),
        );
        expect(r.failureOrNull, isA<NotFound>());
      });

      test('delete removes; deleting a missing id is Ok', () async {
        await repo.upsert(_bm('a', createdAt: t0));
        expect((await repo.delete('a')).isOk, isTrue);
        expect(await all(), isEmpty);
        expect((await repo.delete('a')).isOk, isTrue);
        expect((await repo.delete('never-existed')).isOk, isTrue);
      });

      test('restore re-creates exactly as it was', () async {
        final b = _bm('a', createdAt: t0, title: 'T', attempts: 2);
        await repo.upsert(b);
        await repo.delete('a');
        clock = DateTime.utc(2027);
        expect((await repo.restore(b)).isOk, isTrue);
        expect((await all()).single, b);
      });

      test('orders newest createdAt first, in watch and paging', () async {
        for (var i = 0; i < 5; i++) {
          await repo.upsert(_bm('b$i', createdAt: t0.add(Duration(hours: i))));
        }
        final expected = ['b4', 'b3', 'b2', 'b1', 'b0'];
        expect((await all()).map((b) => b.id), expected);
        expect((await repo.watchBookmarks(limit: 2).first).map((b) => b.id), [
          'b4',
          'b3',
        ]);
      });

      test('paging walks every item exactly once and ends', () async {
        for (var i = 0; i < 7; i++) {
          await repo.upsert(_bm('p$i', createdAt: t0.add(Duration(hours: i))));
        }
        final p1 = (await repo.fetchPage(limit: 3)).valueOrNull!;
        expect(p1.items.map((b) => b.id), ['p6', 'p5', 'p4']);
        expect(p1.nextCursor, isNotNull);
        final p2 = (await repo.fetchPage(
          cursor: p1.nextCursor,
          limit: 3,
        )).valueOrNull!;
        expect(p2.items.map((b) => b.id), ['p3', 'p2', 'p1']);
        expect(p2.nextCursor, isNotNull);
        final p3 = (await repo.fetchPage(
          cursor: p2.nextCursor,
          limit: 3,
        )).valueOrNull!;
        expect(p3.items.map((b) => b.id), ['p0']);
        expect(p3.nextCursor, isNull);
      });

      test('a foreign cursor is a failure, not a throw', () async {
        expect(
          (await repo.fetchPage(cursor: 'nope')).failureOrNull,
          isA<Unknown>(),
        );
      });

      test('findNeedingMetadata filters by status and attempts and honours '
          'limit', () async {
        await repo.upsert(_bm('p0', createdAt: t0));
        await repo.upsert(_bm('p1', createdAt: t0, attempts: 2));
        await repo.upsert(_bm('p3', createdAt: t0, attempts: 3));
        await repo.upsert(
          _bm('done', createdAt: t0, status: MetadataStatus.complete),
        );
        final r = (await repo.findNeedingMetadata()).valueOrNull!;
        expect(r.map((b) => b.id).toSet(), {'p0', 'p1'});
        expect(
          (await repo.findNeedingMetadata(limit: 1)).valueOrNull,
          hasLength(1),
        );
        expect(
          (await repo.findNeedingMetadata(maxAttempts: 1)).valueOrNull!
              .map((b) => b.id),
          ['p0'],
        );
      });

      test('waitForPendingWrites is Ok', () async {
        expect((await repo.waitForPendingWrites()).isOk, isTrue);
      });
    });
  }
}
