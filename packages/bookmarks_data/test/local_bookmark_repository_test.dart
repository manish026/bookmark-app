import 'dart:convert';

import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Bookmark _bm(
  String id, {
  required DateTime createdAt,
  String? title,
  MetadataStatus status = MetadataStatus.pending,
  int attempts = 0,
}) => Bookmark(
  id: id,
  url: 'https://example.com/$id',
  normalizedUrl: 'https://example.com/$id',
  source: BookmarkSource.web,
  title: title,
  metadataStatus: status,
  metadataAttempts: attempts,
  status: BookmarkStatus.unread,
  createdAt: createdAt,
  updatedAt: createdAt,
  savedFrom: SavedFrom.add,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final t0 = DateTime.utc(2026, 11, 14, 10);
  late DateTime clock;
  late LocalBookmarkRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    clock = DateTime.utc(2026, 11, 14, 12);
    repo = LocalBookmarkRepository(now: () => clock);
  });

  Future<List<Bookmark>> all(LocalBookmarkRepository r) async =>
      (await r.fetchPage(limit: 1000)).valueOrNull!.items;

  test('writes are answered at once, so none is ever rejected later', () async {
    await repo.upsert(_bm('a', createdAt: t0));
    expect((await repo.rejectedAmong(['a', 'b'])).valueOrNull, isEmpty);
  });

  test('upsert creates and returns the stored bookmark', () async {
    final b = _bm('a', createdAt: t0);
    expect((await repo.upsert(b)).valueOrNull, b);
    expect(await all(repo), [b]);
  });

  test('upsert on existing id keeps createdAt and filled fields', () async {
    await repo.upsert(_bm('a', createdAt: t0, title: 'Filled'));
    clock = DateTime.utc(2026, 11, 15);
    final r = await repo.upsert(_bm('a', createdAt: clock, title: 'New'));
    final stored = r.valueOrNull!;
    expect(stored.createdAt, t0);
    expect(stored.title, 'Filled');
    expect(stored.updatedAt, clock);
    final items = await all(repo);
    expect(items, hasLength(1));
    expect(items.single.createdAt, t0);
    expect(items.single.updatedAt, clock);
  });

  test('watchBookmarks emits newest first and respects the limit', () async {
    await repo.upsert(_bm('old', createdAt: t0));
    await repo.upsert(_bm('mid', createdAt: t0.add(const Duration(hours: 1))));
    await repo.upsert(_bm('new', createdAt: t0.add(const Duration(hours: 2))));
    final first = await repo.watchBookmarks(limit: 2).first;
    expect(first.map((b) => b.id), ['new', 'mid']);
  });

  test('watchBookmarks emits immediately when empty', () async {
    expect(await repo.watchBookmarks().first, isEmpty);
  });

  test('watchBookmarks reflects later writes and deletes', () async {
    final emissions = <List<String>>[];
    final sub = repo.watchBookmarks().listen(
      (l) => emissions.add([for (final b in l) b.id]),
    );
    await Future<void>.delayed(Duration.zero);
    await repo.upsert(_bm('a', createdAt: t0));
    await Future<void>.delayed(Duration.zero);
    expect(emissions.last, ['a']);
    await repo.delete('a');
    await Future<void>.delayed(Duration.zero);
    expect(emissions.last, isEmpty);
    await sub.cancel();
  });

  test('fetchPage pages with a cursor until exhausted', () async {
    for (var i = 0; i < 5; i++) {
      await repo.upsert(_bm('b$i', createdAt: t0.add(Duration(hours: i))));
    }
    final p1 = (await repo.fetchPage(limit: 2)).valueOrNull!;
    expect(p1.items.map((b) => b.id), ['b4', 'b3']);
    expect(p1.nextCursor, isNotNull);
    final p2 = (await repo.fetchPage(
      cursor: p1.nextCursor,
      limit: 2,
    )).valueOrNull!;
    expect(p2.items.map((b) => b.id), ['b2', 'b1']);
    final p3 = (await repo.fetchPage(
      cursor: p2.nextCursor,
      limit: 2,
    )).valueOrNull!;
    expect(p3.items.map((b) => b.id), ['b0']);
    expect(p3.nextCursor, isNull);
  });

  test('fetchPage rejects a foreign cursor with Unknown', () async {
    expect(
      (await repo.fetchPage(cursor: 'nope')).failureOrNull,
      isA<Unknown>(),
    );
  });

  test('fetchPage with an out-of-range cursor is an empty last page', () async {
    await repo.upsert(_bm('a', createdAt: t0));
    final p = (await repo.fetchPage(cursor: 99)).valueOrNull!;
    expect(p.items, isEmpty);
    expect(p.nextCursor, isNull);
  });

  test(
    'applyMetadata fills only null fields and sets status/attempts',
    () async {
      await repo.upsert(_bm('a', createdAt: t0, title: 'Keep'));
      final r = await repo.applyMetadata(
        id: 'a',
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 1,
          title: 'Overwrite?',
          description: 'Desc',
          imageUrl: 'https://img',
          siteName: 'Site',
        ),
      );
      expect(r.isOk, isTrue);
      final b = (await all(repo)).single;
      expect(b.title, 'Keep');
      expect(b.description, 'Desc');
      expect(b.imageUrl, 'https://img');
      expect(b.siteName, 'Site');
      expect(b.metadataStatus, MetadataStatus.complete);
      expect(b.metadataAttempts, 1);
      expect(b.updatedAt, clock);

      await repo.applyMetadata(
        id: 'a',
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 2,
          description: 'Other',
        ),
      );
      final again = (await all(repo)).single;
      expect(again.description, 'Desc');
      expect(again.metadataAttempts, 2);
    },
  );

  test('applyMetadata on a missing id is NotFound', () async {
    final r = await repo.applyMetadata(
      id: 'ghost',
      patch: const MetadataPatch(status: MetadataStatus.failed, attempts: 3),
    );
    expect(r.failureOrNull, isA<NotFound>());
  });

  test(
    'findNeedingMetadata filters by status and attempts, honours limit',
    () async {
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
      final strict = (await repo.findNeedingMetadata(maxAttempts: 1))
          .valueOrNull!;
      expect(strict.map((b) => b.id), ['p0']);
    },
  );

  test('delete removes, and deleting a missing id is Ok', () async {
    await repo.upsert(_bm('a', createdAt: t0));
    expect((await repo.delete('a')).isOk, isTrue);
    expect(await all(repo), isEmpty);
    expect((await repo.delete('a')).isOk, isTrue);
    expect((await repo.delete('never-existed')).isOk, isTrue);
  });

  test('restore re-creates exactly as it was', () async {
    final b = _bm('a', createdAt: t0, title: 'T', attempts: 2);
    await repo.upsert(b);
    await repo.delete('a');
    clock = DateTime.utc(2027);
    expect((await repo.restore(b)).isOk, isTrue);
    expect((await all(repo)).single, b);
  });

  test('waitForPendingWrites is immediately Ok', () async {
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
  });

  group('persistence', () {
    test('data survives a new instance, with every field', () async {
      final full = Bookmark(
        id: 'a',
        url: 'https://example.com/a?utm=1',
        normalizedUrl: 'https://example.com/a',
        source: BookmarkSource.youtube,
        title: 'T',
        description: 'D',
        imageUrl: 'https://img',
        siteName: 'S',
        metadataStatus: MetadataStatus.partial,
        metadataAttempts: 2,
        status: BookmarkStatus.read,
        createdAt: t0,
        updatedAt: t0.add(const Duration(minutes: 5)),
        savedFrom: SavedFrom.share,
      );
      await repo.upsert(full);
      await repo.upsert(_bm('b', createdAt: t0.add(const Duration(hours: 1))));
      final second = LocalBookmarkRepository(now: () => clock);
      final items = await all(second);
      expect(items.map((b) => b.id), ['b', 'a']);
      expect(items.last, full);
    });

    test('uses the default key and a custom key independently', () async {
      await repo.upsert(_bm('a', createdAt: t0));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('guest_bookmarks_v1'), isNotNull);
      final other = LocalBookmarkRepository(storageKey: 'other_key');
      expect(await all(other), isEmpty);
      await other.upsert(_bm('z', createdAt: t0));
      expect(prefs.getString('other_key'), contains('"z"'));
      expect((await all(repo)).map((b) => b.id), ['a']);
    });

    test('loads data stored before the instance existed', () async {
      final seed = LocalBookmarkRepository();
      await seed.upsert(_bm('a', createdAt: t0));
      final prefs = await SharedPreferences.getInstance();
      SharedPreferences.setMockInitialValues({
        'guest_bookmarks_v1': prefs.getString('guest_bookmarks_v1')!,
      });
      final fresh = LocalBookmarkRepository();
      expect((await all(fresh)).single.id, 'a');
    });
  });

  group('corrupt data', () {
    test('a garbage blob loads as empty and the next write recovers', () async {
      SharedPreferences.setMockInitialValues({
        'guest_bookmarks_v1': '{not json',
      });
      final r = LocalBookmarkRepository(now: () => clock);
      expect(await all(r), isEmpty);
      await r.upsert(_bm('a', createdAt: t0));
      final again = LocalBookmarkRepository(now: () => clock);
      expect((await all(again)).map((b) => b.id), ['a']);
    });

    test('a blob of the wrong shape loads as empty', () async {
      SharedPreferences.setMockInitialValues({'guest_bookmarks_v1': '{"a":1}'});
      expect(await all(LocalBookmarkRepository()), isEmpty);
    });

    test('one corrupt entry is skipped, the rest load', () async {
      SharedPreferences.setMockInitialValues({
        'guest_bookmarks_v1': jsonEncode([
          'junk',
          42,
          {'id': 'no-url'},
          {'url': 'https://noid.com'},
          {
            'id': 'good',
            'url': 'https://good.com',
            'source': 'mastodon',
            'metadataStatus': 'v9',
            'createdAt': t0.toIso8601String(),
            'metadataAttempts': 'x',
          },
        ]),
      });
      final items = await all(LocalBookmarkRepository());
      expect(items, hasLength(1));
      final b = items.single;
      expect(b.id, 'good');
      expect(b.source, BookmarkSource.web);
      expect(b.metadataStatus, MetadataStatus.pending);
      expect(b.metadataAttempts, 0);
      expect(b.createdAt, t0);
    });
  });

  test('concurrent upserts lose nothing', () async {
    await Future.wait([
      for (var i = 0; i < 40; i++)
        repo.upsert(_bm('c$i', createdAt: t0.add(Duration(minutes: i)))),
    ]);
    expect(await all(repo), hasLength(40));
    expect(await all(LocalBookmarkRepository()), hasLength(40));
  });

  test('concurrent mixed writes serialise', () async {
    await repo.upsert(_bm('a', createdAt: t0));
    await Future.wait([
      repo.upsert(_bm('b', createdAt: t0)),
      repo.applyMetadata(
        id: 'a',
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 1,
          title: 'T',
        ),
      ),
      repo.delete('b'),
      repo.upsert(_bm('c', createdAt: t0)),
    ]);
    final items = await all(repo);
    expect(items.map((b) => b.id).toSet(), {'a', 'c'});
    expect(items.firstWhere((b) => b.id == 'a').title, 'T');
  });

  group('two instances over one store (stale tabs)', () {
    Future<LocalBookmarkRepository> tab() async {
      final r = LocalBookmarkRepository(
        preferences: await SharedPreferences.getInstance(),
        now: () => clock,
      );
      SharedPreferences.resetStatic();
      return r;
    }

    test('both tabs saves are persisted', () async {
      final a = await tab();
      final b = await tab();
      await a.upsert(_bm('x', createdAt: t0));
      await b.upsert(_bm('y', createdAt: t0.add(const Duration(hours: 1))));
      expect((await all(LocalBookmarkRepository())).map((e) => e.id), [
        'y',
        'x',
      ]);
      expect((await all(a)).map((e) => e.id), ['y', 'x']);
    });

    test('a delete in one tab is not resurrected by a stale tab', () async {
      final a = await tab();
      final b = await tab();
      await a.upsert(_bm('x', createdAt: t0));
      await b.upsert(_bm('y', createdAt: t0));
      await b.delete('x');
      await a.upsert(_bm('z', createdAt: t0));
      expect((await all(b)).map((e) => e.id).toSet(), {'y', 'z'});
      expect((await all(LocalBookmarkRepository())).map((e) => e.id).toSet(), {
        'y',
        'z',
      });
    });

    test('upsert keeps the other tab createdAt and filled fields', () async {
      final a = await tab();
      final b = await tab();
      await a.upsert(_bm('x', createdAt: t0, title: 'Filled'));
      final stored = (await b.upsert(
        _bm('x', createdAt: t0.add(const Duration(days: 1)), title: 'New'),
      )).valueOrNull!;
      expect(stored.createdAt, t0);
      expect(stored.title, 'Filled');
    });

    test('applyMetadata from a stale tab sees the other tab item', () async {
      final a = await tab();
      final b = await tab();
      await a.upsert(_bm('x', createdAt: t0));
      final r = await b.applyMetadata(
        id: 'x',
        patch: const MetadataPatch(
          status: MetadataStatus.complete,
          attempts: 1,
          title: 'T',
        ),
      );
      expect(r.isOk, isTrue);
      expect((await all(a)).single.title, 'T');
    });

    test('watchers re-emit including the other tab writes', () async {
      final a = await tab();
      final b = await tab();
      final emissions = <List<String>>[];
      final sub = a.watchBookmarks().listen(
        (l) => emissions.add([for (final e in l) e.id]),
      );
      await Future<void>.delayed(Duration.zero);
      await b.upsert(_bm('y', createdAt: t0));
      await a.upsert(_bm('x', createdAt: t0.add(const Duration(hours: 1))));
      await Future<void>.delayed(Duration.zero);
      expect(emissions.last, ['x', 'y']);
      await sub.cancel();
    });

    test('concurrent calls on each instance stay serialised', () async {
      final a = await tab();
      final b = await tab();
      await Future.wait([
        for (var i = 0; i < 10; i++)
          a.upsert(_bm('a$i', createdAt: t0.add(Duration(minutes: i)))),
      ]);
      await Future.wait([
        for (var i = 0; i < 10; i++)
          b.upsert(_bm('b$i', createdAt: t0.add(Duration(minutes: i)))),
      ]);
      expect(await all(a), hasLength(20));
      expect(await all(b), hasLength(20));
    });
  });
}
