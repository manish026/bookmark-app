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

/// Rejects upserts whose URL is in [rejected] with [failure].
class _Rejecting extends InMemoryBookmarkRepository {
  _Rejecting(this.rejected, [this.failure = const PermissionDenied('rules')]);
  final Set<String> rejected;
  final Failure failure;

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    if (rejected.contains(bookmark.url)) return Result.err(failure);
    return super.upsert(bookmark);
  }
}

class _Spy extends InMemoryBookmarkRepository {
  _Spy(this.calls);
  final List<String> calls;

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) {
    calls.add(bookmark.id);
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

  test('new remote items carry favourite, tags and status', () async {
    final a = bookmark('https://a.com/').copyWith(
      isFavorite: true,
      tags: ['work', 'read later'],
      status: BookmarkStatus.archived,
    );
    await local.upsert(a);
    expect((await make()()).valueOrNull, 1);
    expect(remote.snapshot.single, a);
  });

  test('an existing remote item keeps its own favourite, tags and status '
      '(only updatedAt is bumped)', () async {
    final remoteA = bookmark('https://a.com/').copyWith(tags: ['remote']);
    await remote.upsert(remoteA);
    final later = t0.add(const Duration(days: 1));
    await local.upsert(
      bookmark('https://a.com/', createdAt: later).copyWith(
        isFavorite: true,
        tags: ['local'],
        status: BookmarkStatus.archived,
      ),
    );
    expect((await make()()).valueOrNull, 1);
    expect(remote.snapshot.single, remoteA.copyWith(updatedAt: later));
  });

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

  group('batches', () {
    test('each batch is confirmed and deleted locally before the next is '
        'sent, so a run that stops leaves only unconfirmed items', () async {
      for (var i = 0; i < 45; i++) {
        await local.upsert(
          bookmark('https://p.com/$i', createdAt: t0.add(Duration(minutes: i))),
        );
      }
      // The 31st upload fails: batch 1 (20) is confirmed, batch 2 is not.
      final failing = _FailingAfter(30);

      final r = await MigrateGuestBookmarks(
        local: local,
        remote: failing,
      ).callDetailed();

      expect(r.failureOrNull, isA<Offline>());
      expect(failing.snapshot, hasLength(30));
      expect(local.snapshot, hasLength(25));
      final left = local.snapshot.map((b) => b.id).toSet();
      expect(
        failing.snapshot.where((b) => left.contains(b.id)),
        hasLength(10),
        reason: 'only the unconfirmed batch is still local',
      );
      expect(failing.waitTimeouts, hasLength(1));
    });

    test('a clean run confirms once per batch', () async {
      for (var i = 0; i < 45; i++) {
        await local.upsert(bookmark('https://p.com/$i'));
      }
      final r = await make().callDetailed();
      expect(r.valueOrNull!.migrated, 45);
      expect(remote.waitTimeouts, hasLength(3));
      expect(local.snapshot, isEmpty);
    });

    test(
      'a failed confirmation of a later batch keeps only that batch',
      () async {
        for (var i = 0; i < 25; i++) {
          await local.upsert(
            bookmark(
              'https://p.com/$i',
              createdAt: t0.add(Duration(minutes: i)),
            ),
          );
        }
        final flaky = _FailSecondWait();
        final r = await MigrateGuestBookmarks(
          local: local,
          remote: flaky,
        ).callDetailed();
        expect(r.failureOrNull, isA<Offline>());
        expect(local.snapshot, hasLength(5));
      },
    );
  });

  group('permanently rejected items are skipped', () {
    test('partial rejection: others migrate, rejected stay local', () async {
      final rejecting = _Rejecting({'https://bad.com/'});
      final good1 = bookmark('https://a.com/', createdAt: t0);
      final bad = bookmark(
        'https://bad.com/',
        createdAt: t0.add(const Duration(minutes: 1)),
      );
      final good2 = bookmark(
        'https://b.com/',
        createdAt: t0.add(const Duration(minutes: 2)),
      );
      for (final b in [good1, bad, good2]) {
        await local.upsert(b);
      }
      final use = MigrateGuestBookmarks(local: local, remote: rejecting);
      final detailed = await use.callDetailed();
      final value = detailed.valueOrNull!;
      expect(value.migrated, 2);
      expect(value.skippedIds, [bad.id]);
      expect(local.snapshot, [bad]);
      expect(rejecting.snapshot.map((b) => b.id).toSet(), {good1.id, good2.id});
    });

    test('call() returns Ok(migrated count) with skips', () async {
      final rejecting = _Rejecting({'https://bad.com/'});
      await local.upsert(bookmark('https://bad.com/'));
      await local.upsert(bookmark('https://a.com/'));
      final r = await MigrateGuestBookmarks(local: local, remote: rejecting)();
      expect(r, const Result<int>.ok(1));
      expect(local.snapshot.single.url, 'https://bad.com/');
    });

    test('all rejected: Ok(0), everything stays local', () async {
      final rejecting = _Rejecting({'https://a.com/', 'https://b.com/'});
      final a = bookmark('https://a.com/');
      final b = bookmark('https://b.com/');
      await local.upsert(a);
      await local.upsert(b);
      final r = await MigrateGuestBookmarks(
        local: local,
        remote: rejecting,
      ).callDetailed();
      expect(r.valueOrNull!.migrated, 0);
      expect(r.valueOrNull!.skippedIds.toSet(), {a.id, b.id});
      expect(local.snapshot, hasLength(2));
      expect(rejecting.snapshot, isEmpty);
    });

    test('InvalidUrl is skipped like PermissionDenied', () async {
      final rejecting = _Rejecting({
        'https://bad.com/',
      }, const InvalidUrl('too long'));
      final bad = bookmark('https://bad.com/');
      await local.upsert(bad);
      await local.upsert(bookmark('https://a.com/'));
      final r = await MigrateGuestBookmarks(
        local: local,
        remote: rejecting,
      ).callDetailed();
      expect(r.valueOrNull!.migrated, 1);
      expect(r.valueOrNull!.skippedIds, [bad.id]);
      expect(local.snapshot, [bad]);
    });

    test('a skip does not bypass the flush: flush failure aborts', () async {
      final rejecting = _Rejecting({'https://bad.com/'})
        ..waitForPendingWritesFailure = const Offline('flush');
      await local.upsert(bookmark('https://bad.com/'));
      await local.upsert(bookmark('https://a.com/'));
      final r = await MigrateGuestBookmarks(
        local: local,
        remote: rejecting,
      ).callDetailed();
      expect(r.failureOrNull, const Offline('flush'));
      expect(local.snapshot, hasLength(2));
    });

    for (final failure in const <Failure>[
      Offline('x'),
      Unknown('x'),
      Unauthenticated('x'),
    ]) {
      test('transient ${failure.runtimeType} aborts and keeps all', () async {
        final rejecting = _Rejecting({'https://b.com/'}, failure);
        await local.upsert(bookmark('https://a.com/'));
        await local.upsert(bookmark('https://b.com/'));
        await local.upsert(bookmark('https://c.com/'));
        final r = await MigrateGuestBookmarks(
          local: local,
          remote: rejecting,
        ).callDetailed();
        expect(r.failureOrNull, failure);
        expect(local.snapshot, hasLength(3));
      });
    }

    test('over-long URLs are skipped before upload', () async {
      final calls = <String>[];
      final spy = _Spy(calls);
      final long = bookmark('https://a.com/${'x' * 2040}');
      final ok = bookmark('https://b.com/');
      await local.upsert(long);
      await local.upsert(ok);
      final r = await MigrateGuestBookmarks(
        local: local,
        remote: spy,
      ).callDetailed();
      expect(r.valueOrNull!.migrated, 1);
      expect(r.valueOrNull!.skippedIds, [long.id]);
      expect(calls, [ok.id]);
      expect(local.snapshot, [long]);
    });

    test('a late server rejection consumed by ANOTHER waiter (a sign-out '
        'flushing the same repository) still keeps the refused item', () async {
      final bad = bookmark('https://bad.com/');
      final good = bookmark('https://good.com/');
      final shared = _OtherWaiter()
        ..rejectLater[bad.id] = const PermissionDenied('rules');
      await local.upsert(bad);
      await local.upsert(good);

      final r = await MigrateGuestBookmarks(
        local: local,
        remote: shared,
      ).callDetailed();

      expect(shared.otherWaiterSaw, isA<PermissionDenied>());
      expect(r.valueOrNull!.migrated, 1);
      expect(r.valueOrNull!.skippedIds, [bad.id]);
      expect(local.snapshot, [bad]);
      expect(shared.snapshot.single.id, good.id);
    });

    test('its own late rejection reported by the flush skips that item and '
        'still migrates the rest', () async {
      final bad = bookmark('https://bad.com/');
      final good = bookmark('https://good.com/');
      remote.rejectLater[bad.id] = const InvalidUrl('too long');
      await local.upsert(bad);
      await local.upsert(good);

      final r = await make().callDetailed();

      expect(r.valueOrNull!.migrated, 1);
      expect(r.valueOrNull!.skippedIds, [bad.id]);
      expect(local.snapshot, [bad]);
    });

    test('excluded ids are neither sent nor deleted', () async {
      final calls = <String>[];
      final spy = _Spy(calls);
      final known = bookmark('https://known-bad.com/');
      final ok = bookmark('https://ok.com/');
      await local.upsert(known);
      await local.upsert(ok);

      final r = await MigrateGuestBookmarks(
        local: local,
        remote: spy,
      ).callDetailed(exclude: {known.id});

      expect(calls, [ok.id]);
      expect(r.valueOrNull!.migrated, 1);
      expect(r.valueOrNull!.skippedIds, isEmpty);
      expect(local.snapshot, [known]);
    });

    test('migrated + skipped is reported for a clean run', () async {
      await local.upsert(bookmark('https://a.com/'));
      final r = await make().callDetailed();
      expect(r.valueOrNull!.migrated, 1);
      expect(r.valueOrNull!.skippedIds, isEmpty);
    });
  });
}

/// A remote shared with another flusher: right after each upload, someone
/// else (a sign-out in the same session) waits for the pending writes and
/// so consumes the one-time rejection report.
class _OtherWaiter extends InMemoryBookmarkRepository {
  Failure? otherWaiterSaw;

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    final r = await super.upsert(bookmark);
    final seen = (await super.waitForPendingWrites()).failureOrNull;
    otherWaiterSaw ??= seen;
    return r;
  }
}

/// The second confirmation fails as offline.
class _FailSecondWait extends InMemoryBookmarkRepository {
  int waits = 0;

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (++waits == 2) return const Result.err(Offline('down'));
    return super.waitForPendingWrites(timeout: timeout);
  }
}

class _BrokenFetch extends InMemoryBookmarkRepository {
  @override
  Future<Result<BookmarkPage>> fetchPage({
    Object? cursor,
    int limit = 50,
  }) async => const Result.err(Unknown('read'));
}
