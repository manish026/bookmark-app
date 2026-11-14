import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

class _FailingAfter extends InMemoryBookmarkRepository {
  _FailingAfter(this.allowed);
  final int allowed;
  int calls = 0;

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    if (calls++ >= allowed) return const Result.err(Offline('down'));
    return super.upsert(bookmark);
  }
}

class _ThrowingDelete extends InMemoryBookmarkRepository {
  @override
  Future<Result<void>> delete(String id) async =>
      const Result.err(Unknown('disk'));
}

void main() {
  late InMemoryBookmarkRepository local;
  late InMemoryBookmarkRepository remote;

  setUp(() {
    local = InMemoryBookmarkRepository();
    remote = InMemoryBookmarkRepository();
  });

  MigrateGuestBookmarks make() =>
      MigrateGuestBookmarks(local: local, remote: remote);

  test('moves everything to remote and clears local', () async {
    final a = bookmark('https://a.com/', createdAt: t0);
    final b = bookmark(
      'https://b.com/',
      createdAt: t0.add(const Duration(hours: 1)),
    );
    await local.upsert(a);
    await local.upsert(b);
    final r = await make()();
    expect(r.valueOrNull, 2);
    expect(local.snapshot, isEmpty);
    expect(remote.snapshot, [b, a]);
  });

  test('new remote items keep their local createdAt', () async {
    final a = bookmark('https://a.com/', createdAt: t0, title: 'T');
    await local.upsert(a);
    await make()();
    expect(remote.snapshot.single.createdAt, t0);
    expect(remote.snapshot.single.title, 'T');
  });

  test(
    'dedupes against an existing remote item and keeps its fields',
    () async {
      final remoteA = bookmark(
        'https://a.com/',
        createdAt: t0,
        title: 'Remote title',
        status: MetadataStatus.complete,
      );
      await remote.upsert(remoteA);
      final localA = bookmark(
        'https://a.com/',
        createdAt: t0.add(const Duration(days: 3)),
        title: 'Local title',
      );
      await local.upsert(localA);
      final r = await make()();
      expect(r.valueOrNull, 1);
      expect(remote.snapshot, hasLength(1));
      expect(remote.snapshot.single.createdAt, t0);
      expect(remote.snapshot.single.title, 'Remote title');
      expect(local.snapshot, isEmpty);
    },
  );

  test('empty local is Ok(0) and still flushes', () async {
    expect((await make()()).valueOrNull, 0);
    remote.waitForPendingWritesFailure = const Offline();
    expect((await make()()).failureOrNull, isA<Offline>());
  });

  test('partial failure returns the failure and deletes nothing', () async {
    final failing = _FailingAfter(2);
    for (var i = 0; i < 4; i++) {
      await local.upsert(bookmark('https://x.com/$i'));
    }
    final r = await MigrateGuestBookmarks(local: local, remote: failing)();
    expect(r.failureOrNull, isA<Offline>());
    expect(local.snapshot, hasLength(4));
  });

  test('offline flush keeps all local', () async {
    await local.upsert(bookmark('https://a.com/'));
    await local.upsert(bookmark('https://b.com/'));
    remote.waitForPendingWritesFailure = const Offline('flush');
    final r = await make()();
    expect(r.failureOrNull, const Offline('flush'));
    expect(local.snapshot, hasLength(2));
  });

  test('a local delete failure is returned', () async {
    final stuck = _ThrowingDelete();
    await stuck.upsert(bookmark('https://a.com/'));
    final r = await MigrateGuestBookmarks(local: stuck, remote: remote)();
    expect(r.failureOrNull, isA<Unknown>());
    expect(remote.snapshot, hasLength(1));
  });

  test('a failing local read returns the failure and writes nothing', () async {
    final broken = _BrokenFetch();
    final r = await MigrateGuestBookmarks(local: broken, remote: remote)();
    expect(r.failureOrNull, isA<Unknown>());
    expect(remote.snapshot, isEmpty);
  });

  test('pages across more than 50 items', () async {
    for (var i = 0; i < 123; i++) {
      await local.upsert(
        bookmark('https://p.com/$i', createdAt: t0.add(Duration(minutes: i))),
      );
    }
    final r = await make()();
    expect(r.valueOrNull, 123);
    expect(remote.snapshot, hasLength(123));
    expect(local.snapshot, isEmpty);
  });

  test('retry after failure succeeds and re-run is a no-op', () async {
    await local.upsert(bookmark('https://a.com/'));
    remote.waitForPendingWritesFailure = const Offline();
    expect((await make()()).isOk, isFalse);
    remote.waitForPendingWritesFailure = null;
    expect((await make()()).valueOrNull, 1);
    expect(remote.snapshot, hasLength(1));
    expect((await make()()).valueOrNull, 0);
    expect(remote.snapshot, hasLength(1));
  });
}

class _BrokenFetch extends InMemoryBookmarkRepository {
  @override
  Future<Result<BookmarkPage>> fetchPage({
    Object? cursor,
    int limit = 50,
  }) async => const Result.err(Unknown('read'));
}
