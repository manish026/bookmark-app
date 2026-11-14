import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('InMemoryBookmarkRepository', () {
    test(
      'upsert stores and returns; duplicate keeps createdAt and fields',
      () async {
        final repo = InMemoryBookmarkRepository();
        final first = bookmark('https://a.com/', title: 'T');
        await repo.upsert(first);
        final later = bookmark(
          'https://a.com/',
          createdAt: t0.add(const Duration(hours: 1)),
        );
        final stored = (await repo.upsert(later)).valueOrNull!;
        expect(stored.createdAt, t0);
        expect(stored.title, 'T');
        expect(stored.updatedAt, later.updatedAt);
      },
    );

    test('applyMetadata never overwrites non-null fields', () async {
      final repo = InMemoryBookmarkRepository();
      final b = bookmark('https://a.com/', title: 'Keep');
      await repo.upsert(b);
      await repo.applyMetadata(
        id: b.id,
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 1,
          title: 'New',
          description: 'D',
        ),
      );
      final got = repo.snapshot.single;
      expect(got.title, 'Keep');
      expect(got.description, 'D');
      expect(got.metadataStatus, MetadataStatus.complete);
      expect(got.metadataAttempts, 1);
    });

    test('applyMetadata on missing id is NotFound', () async {
      final r = await InMemoryBookmarkRepository().applyMetadata(
        id: 'nope',
        patch: const MetadataPatch(status: MetadataStatus.failed, attempts: 1),
      );
      expect(r.failureOrNull, isA<NotFound>());
    });

    test('orders newest first and pages with a cursor', () async {
      final repo = InMemoryBookmarkRepository();
      for (var i = 0; i < 5; i++) {
        await repo.upsert(
          bookmark('https://a.com/$i', createdAt: t0.add(Duration(minutes: i))),
        );
      }
      final p1 = (await repo.fetchPage(limit: 2)).valueOrNull!;
      expect(p1.items.map((b) => b.url), [
        'https://a.com/4',
        'https://a.com/3',
      ]);
      final p2 = (await repo.fetchPage(
        cursor: p1.nextCursor,
        limit: 2,
      )).valueOrNull!;
      expect(p2.items.map((b) => b.url), [
        'https://a.com/2',
        'https://a.com/1',
      ]);
      final p3 = (await repo.fetchPage(
        cursor: p2.nextCursor,
        limit: 2,
      )).valueOrNull!;
      expect(p3.items.map((b) => b.url), ['https://a.com/0']);
      expect(p3.nextCursor, isNull);
    });

    test('watchBookmarks emits current then on every change', () async {
      final repo = InMemoryBookmarkRepository();
      final seen = <int>[];
      final sub = repo.watchBookmarks().listen((l) => seen.add(l.length));
      await Future<void>.delayed(Duration.zero);
      final b = bookmark('https://a.com/');
      await repo.upsert(b);
      await repo.delete(b.id);
      await repo.restore(b);
      await Future<void>.delayed(Duration.zero);
      expect(seen, [0, 1, 0, 1]);
      await sub.cancel();
    });

    test('delete missing id succeeds; restore re-creates exactly', () async {
      final repo = InMemoryBookmarkRepository();
      expect((await repo.delete('missing')).isOk, isTrue);
      final b = bookmark('https://a.com/', title: 'T');
      await repo.restore(b);
      expect(repo.snapshot.single, b);
    });

    test('findNeedingMetadata filters by status and attempts', () async {
      final repo = InMemoryBookmarkRepository();
      await repo.upsert(bookmark('https://a.com/1'));
      await repo.upsert(bookmark('https://a.com/2', attempts: 3));
      await repo.upsert(
        bookmark('https://a.com/3', status: MetadataStatus.complete),
      );
      final got = (await repo.findNeedingMetadata()).valueOrNull!;
      expect(got.map((b) => b.url), ['https://a.com/1']);
    });

    test('scripted failures are returned', () async {
      final repo = InMemoryBookmarkRepository()
        ..upsertFailure = const Offline()
        ..waitForPendingWritesFailure = const Offline();
      expect(
        (await repo.upsert(bookmark('https://a.com/'))).failureOrNull,
        const Offline(),
      );
      expect(
        (await repo.waitForPendingWrites()).failureOrNull,
        const Offline(),
      );
    });
  });

  group('FakeMetadataFetcher', () {
    test('returns scripted result per URL and records calls', () async {
      final fake = FakeMetadataFetcher()
        ..script('https://a.com/', const Ok(Metadata(title: 'A')));
      expect(
        (await fake.fetch(Uri.parse('https://a.com/'))).valueOrNull?.title,
        'A',
      );
      expect(
        (await fake.fetch(Uri.parse('https://b.com/'))).failureOrNull,
        isA<MetadataUnavailable>(),
      );
      expect(fake.calls, [
        Uri.parse('https://a.com/'),
        Uri.parse('https://b.com/'),
      ]);
    });
  });

  group('InMemoryPendingQueue', () {
    test('entriesFor returns own and untagged; countFor only own', () async {
      final q = InMemoryPendingQueue();
      await q.enqueue(share('https://a.com/', uid: 'u1'));
      await q.enqueue(share('https://b.com/', uid: 'u2'));
      await q.enqueue(share('https://c.com/'));
      expect((await q.entriesFor('u1')).map((e) => e.url), [
        'https://a.com/',
        'https://c.com/',
      ]);
      expect(await q.countFor('u1'), 1);
      expect(await q.countFor('u2'), 1);
    });

    test('remove deletes one matching entry', () async {
      final q = InMemoryPendingQueue();
      final s = share('https://a.com/', uid: 'u1');
      await q.enqueue(s);
      await q.remove(s);
      expect(q.entries, isEmpty);
    });

    test('drainNativeInbox moves inbox entries into the queue', () async {
      final q = InMemoryPendingQueue()
        ..nativeInbox = [share('https://a.com/', uid: 'u1')];
      await q.drainNativeInbox(uid: 'u1');
      expect(q.nativeInbox, isEmpty);
      expect(await q.countFor('u1'), 1);
      expect(q.drainCalls, 1);
    });
  });
}
