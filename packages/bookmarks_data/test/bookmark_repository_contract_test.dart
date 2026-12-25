import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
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
    'InMemoryBookmarkRepository': (clock) =>
        InMemoryBookmarkRepository(now: clock),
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

      test(
        'applySummary fills only what is empty and survives storage',
        () async {
          await repo.upsert(_bm('a', createdAt: t0, title: 'T'));
          const patch = SummaryPatch(
            attempts: 1,
            summary: 'Short.',
            summaryHi: 'छोटा।',
            tags: ['ai', 'agents'],
          );
          expect((await repo.applySummary(id: 'a', patch: patch)).isOk, isTrue);
          var b = (await all()).single;
          expect(b.summary, 'Short.');
          expect(b.summaryHi, 'छोटा।');
          expect(b.summaryAttempts, 1);
          expect(b.tags, ['ai', 'agents']);
          expect(b.title, 'T');
          expect(b.createdAt, t0);
          await repo.setTags('a', ['mine']);
          await repo.applySummary(
            id: 'a',
            patch: const SummaryPatch(
              attempts: 2,
              summary: 'Other',
              tags: ['other'],
            ),
          );
          b = (await all()).single;
          expect(b.summary, 'Short.');
          expect(b.tags, ['mine']);
          expect(b.summaryAttempts, 2);
        },
      );

      test('applySummary checks the id and the tags', () async {
        final missing = await repo.applySummary(
          id: 'ghost',
          patch: const SummaryPatch(attempts: 1),
        );
        expect(missing.failureOrNull, isA<NotFound>());
        await repo.upsert(_bm('a', createdAt: t0));
        final bad = await repo.applySummary(
          id: 'a',
          patch: SummaryPatch(attempts: 1, tags: ['x' * 41]),
        );
        expect(bad.failureOrNull, isA<InvalidInput>());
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

      group('favourite, status and tags', () {
        final later = DateTime.utc(2026, 11, 20);

        Future<Bookmark> seeded() async {
          final b = _bm(
            'a',
            createdAt: t0,
            title: 'T',
            description: 'D',
            status: MetadataStatus.complete,
            attempts: 2,
          );
          await repo.upsert(b);
          clock = later;
          return b;
        }

        test('setFavorite sets and clears, bumping updatedAt only', () async {
          final b = await seeded();
          expect((await repo.setFavorite('a', true)).isOk, isTrue);
          expect(
            (await all()).single,
            b.copyWith(isFavorite: true, updatedAt: later),
          );
          expect((await repo.setFavorite('a', false)).isOk, isTrue);
          expect((await all()).single, b.copyWith(updatedAt: later));
        });

        test(
          'setStatus archives and restores, bumping updatedAt only',
          () async {
            final b = await seeded();
            expect(
              (await repo.setStatus('a', BookmarkStatus.archived)).isOk,
              isTrue,
            );
            expect(
              (await all()).single,
              b.copyWith(status: BookmarkStatus.archived, updatedAt: later),
            );
            expect(
              (await repo.setStatus('a', BookmarkStatus.read)).isOk,
              isTrue,
            );
            expect((await all()).single.status, BookmarkStatus.read);
            expect(
              (await repo.setStatus('a', BookmarkStatus.unread)).isOk,
              isTrue,
            );
            expect((await all()).single, b.copyWith(updatedAt: later));
          },
        );

        test('setTags stores exactly as given; empty clears', () async {
          final b = await seeded();
          expect((await repo.setTags('a', ['B', 'a', 'B'])).isOk, isTrue);
          expect(
            (await all()).single,
            b.copyWith(tags: ['B', 'a', 'B'], updatedAt: later),
          );
          expect((await repo.setTags('a', const [])).isOk, isTrue);
          expect((await all()).single, b.copyWith(updatedAt: later));
        });

        test('setTags accepts 20 tags of 40 chars, rejects 21 tags or a '
            '41-char or empty tag with InvalidInput (before the id is looked up), and '
            'changes nothing', () async {
          final b = await seeded();
          final max = [
            for (var i = 0; i < 20; i++) '${'x' * 38}${i ~/ 10}${i % 10}',
          ];
          final tooMany = [...max, 'y'];
          for (final bad in [
            tooMany,
            ['x' * 41],
            ['ok', '😀' * 21],
            ['ok', ''],
            ['ok', 'a\nb'],
          ]) {
            expect(
              (await repo.setTags('a', bad)).failureOrNull,
              isA<InvalidInput>(),
            );
            expect(
              (await repo.setTags('ghost', bad)).failureOrNull,
              isA<InvalidInput>(),
            );
          }
          expect((await all()).single, b);
          expect((await repo.setTags('a', max)).isOk, isTrue);
          expect((await all()).single.tags, max);
        });

        test(
          'every setter on a missing id is NotFound and creates nothing',
          () async {
            await seeded();
            expect(
              (await repo.setFavorite('ghost', true)).failureOrNull,
              isA<NotFound>(),
            );
            expect(
              (await repo.setStatus(
                'ghost',
                BookmarkStatus.archived,
              )).failureOrNull,
              isA<NotFound>(),
            );
            expect(
              (await repo.setTags('ghost', ['a'])).failureOrNull,
              isA<NotFound>(),
            );
            expect((await all()).map((b) => b.id), ['a']);
          },
        );

        test('setters on a deleted id are NotFound', () async {
          await seeded();
          await repo.delete('a');
          expect(
            (await repo.setFavorite('a', true)).failureOrNull,
            isA<NotFound>(),
          );
          expect(await all(), isEmpty);
        });

        test('ordering is unaffected by the setters', () async {
          for (var i = 0; i < 4; i++) {
            await repo.upsert(
              _bm('o$i', createdAt: t0.add(Duration(hours: i))),
            );
          }
          clock = later;
          await repo.setFavorite('o0', true);
          await repo.setTags('o1', ['t']);
          await repo.setStatus('o2', BookmarkStatus.archived);
          expect((await all()).map((b) => b.id), ['o3', 'o2', 'o1', 'o0']);
          expect((await repo.watchBookmarks(limit: 2).first).map((b) => b.id), [
            'o3',
            'o2',
          ]);
        });

        test('concurrent setters on one and several ids all apply', () async {
          final b = await seeded();
          await repo.upsert(
            _bm('z', createdAt: t0.add(const Duration(hours: 1))),
          );
          final results = await Future.wait([
            repo.setFavorite('a', true),
            repo.setTags('a', ['x', 'y']),
            repo.setStatus('a', BookmarkStatus.archived),
            repo.setFavorite('z', true),
            repo.setTags('z', ['z']),
            repo.setStatus('z', BookmarkStatus.read),
          ]);
          expect(results.every((r) => r.isOk), isTrue);
          final items = {for (final i in await all()) i.id: i};
          expect(
            items['a'],
            b.copyWith(
              isFavorite: true,
              tags: ['x', 'y'],
              status: BookmarkStatus.archived,
              updatedAt: later,
            ),
          );
          expect(items['z']!.isFavorite, isTrue);
          expect(items['z']!.tags, ['z']);
          expect(items['z']!.status, BookmarkStatus.read);
        });

        test(
          'upsert of an existing id keeps favourite, tags and status',
          () async {
            await seeded();
            await repo.setFavorite('a', true);
            await repo.setTags('a', ['keep']);
            await repo.setStatus('a', BookmarkStatus.archived);
            clock = DateTime.utc(2026, 12);
            final stored = (await repo.upsert(_bm('a', createdAt: clock)))
                .valueOrNull!;
            for (final x in [stored, (await all()).single]) {
              expect(x.isFavorite, isTrue);
              expect(x.tags, ['keep']);
              expect(x.status, BookmarkStatus.archived);
              expect(x.createdAt, t0);
              expect(x.title, 'T');
              expect(x.updatedAt, clock);
            }
          },
        );

        test(
          'restore brings back favourite, tags and status exactly',
          () async {
            final b = (await seeded()).copyWith(
              isFavorite: true,
              tags: ['r'],
              status: BookmarkStatus.archived,
            );
            await repo.delete('a');
            expect((await repo.restore(b)).isOk, isTrue);
            expect((await all()).single, b);
          },
        );

        test('watchBookmarks emits the change', () async {
          await seeded();
          final expectation = expectLater(
            repo.watchBookmarks(),
            emitsThrough(
              predicate<List<Bookmark>>(
                (l) => l.length == 1 && l.single.tags.contains('seen'),
              ),
            ),
          );
          await repo.setTags('a', ['seen']);
          await expectation;
        });
      });
    });
  }
}
