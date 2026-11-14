import 'dart:async';

import 'package:bookmark_app/di/guest_migrator.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

Bookmark _bookmark(String path, DateTime createdAt) {
  final url = 'https://example.com/$path';
  return Bookmark(
    id: bookmarkIdFor(url),
    url: url,
    normalizedUrl: url,
    source: BookmarkSource.web,
    metadataStatus: MetadataStatus.pending,
    status: BookmarkStatus.unread,
    createdAt: createdAt,
    updatedAt: createdAt,
    savedFrom: SavedFrom.add,
  );
}

void main() {
  late InMemoryBookmarkRepository local;
  late InMemoryBookmarkRepository remoteStore;
  late GatedRepository remote;
  late FakeAuthRepository auth;
  late List<int> migrated;
  late InMemorySkippedGuestLinksStore skipped;
  late GuestMigrator migrator;

  const uid = 'test-uid';

  setUp(() async {
    local = InMemoryBookmarkRepository();
    remoteStore = InMemoryBookmarkRepository();
    remote = GatedRepository(remoteStore);
    auth = FakeAuthRepository(
      initialState: const SignedIn(FakeAuthRepository.defaultUser),
    );
    migrated = [];
    skipped = InMemorySkippedGuestLinksStore();
    migrator = GuestMigrator(
      local: local,
      auth: auth,
      skipped: skipped,
      onMigrated: migrated.add,
    );
    await local.upsert(_bookmark('a', DateTime.utc(2026, 1, 1)));
    await local.upsert(_bookmark('b', DateTime.utc(2026, 1, 2)));
  });

  tearDown(() => auth.dispose());

  test('uploads every guest bookmark with its createdAt, then clears the '
      'guest store and reports the count', () async {
    final result = await migrator.migrate(uid, remote);

    expect(result?.valueOrNull, 2);
    expect(remoteStore.snapshot.map((b) => b.createdAt), [
      DateTime.utc(2026, 1, 2),
      DateTime.utc(2026, 1, 1),
    ]);
    expect(local.snapshot, isEmpty);
    expect(migrated, [2]);
  });

  test('does nothing when the guest store is empty', () async {
    await local.delete(_bookmark('a', DateTime.utc(2026)).id);
    await local.delete(_bookmark('b', DateTime.utc(2026)).id);

    final result = await migrator.migrate(uid, remote);

    expect(result, isNull);
    expect(remote.upserts, 0);
    expect(migrated, isEmpty);
  });

  test('a failed upload keeps the guest data, reports nothing, and a later '
      'run succeeds', () async {
    remoteStore.upsertFailure = const Offline();

    final failed = await migrator.migrate(uid, remote);

    expect(failed?.failureOrNull, isA<Offline>());
    expect(local.snapshot, hasLength(2));
    expect(migrated, isEmpty);

    remoteStore.upsertFailure = null;
    final retried = await migrator.migrate(uid, remote);

    expect(retried?.valueOrNull, 2);
    expect(local.snapshot, isEmpty);
    expect(migrated, [2]);
  });

  test('never runs twice at once: a second start waits for the first and '
      'then finds nothing left', () async {
    remote.gate = Completer<void>();

    final first = migrator.migrate(uid, remote);
    final second = migrator.migrate(uid, remote);
    await pumpEventQueue();
    expect(remote.upserts, 2, reason: 'only the first run is uploading');

    remote.gate!.complete();
    final results = await Future.wait([first, second]);

    expect(results.first?.valueOrNull, 2);
    expect(results.last, isNull);
    expect(remote.upserts, 2);
    expect(migrated, [2]);
  });

  test(
    'signing out before the upload is confirmed keeps the guest data',
    () async {
      remote.gate = Completer<void>();

      final run = migrator.migrate(uid, remote);
      await pumpEventQueue();
      auth.emit(const SignedOut());
      remote.gate!.complete();
      final result = await run;

      expect(result?.failureOrNull, isA<Unauthenticated>());
      expect(local.snapshot, hasLength(2));
      expect(migrated, isEmpty);
    },
  );

  test('a different account signing in before confirmation keeps the guest '
      'data', () async {
    remote.gate = Completer<void>();

    final run = migrator.migrate(uid, remote);
    await pumpEventQueue();
    auth.emit(const SignedIn(AuthUser(uid: 'someone-else')));
    remote.gate!.complete();
    final result = await run;

    expect(result?.failureOrNull, isA<Unauthenticated>());
    expect(local.snapshot, hasLength(2));
  });

  test('does not start for a session that already ended', () async {
    auth.emit(const SignedOut());

    final result = await migrator.migrate(uid, remote);

    expect(result, isNull);
    expect(remote.upserts, 0);
    expect(local.snapshot, hasLength(2));
  });

  group('refused links (finding 4)', () {
    late Bookmark bad;

    setUp(() async {
      bad = _bookmark('refused', DateTime.utc(2026, 1, 3));
      await local.upsert(bad);
      remoteStore.rejectLater[bad.id] = const PermissionDenied('rules');
    });

    test('are remembered on the device and never sent again', () async {
      final first = await migrator.migrate(uid, remote);
      expect(first?.valueOrNull, 2);
      expect(skipped.ids, {bad.id});
      expect(local.snapshot.single.id, bad.id);
      final sent = remote.upserts;

      final second = await migrator.migrate(uid, remote);

      expect(second, isNull, reason: 'nothing left worth sending');
      expect(remote.upserts, sent);
    });

    test('do not count as guest links still waiting', () async {
      await migrator.migrate(uid, remote);
      expect(local.snapshot, hasLength(1));
      expect(await migrator.hasGuestBookmarks(), isFalse);
      expect(await migrator.guestLinkCounts(), (waiting: 0, refused: 1));
    });

    test('a refusal at once (not late) is remembered too', () async {
      remoteStore.rejectLater.clear();
      final refusing = _RefusingRepository({bad.id});
      await migrator.migrate(uid, refusing);
      expect(skipped.ids, {bad.id});
      expect(await migrator.hasGuestBookmarks(), isFalse);
    });

    test('are forgotten once the guest store no longer has them', () async {
      await migrator.migrate(uid, remote);
      await local.delete(bad.id);
      await local.upsert(_bookmark('new', DateTime.utc(2026, 2)));

      expect(await migrator.hasGuestBookmarks(), isTrue);
      await migrator.migrate(uid, remote);

      expect(skipped.ids, isEmpty);
    });

    test('a guest link saved again later with the same id is still not '
        'sent while remembered', () async {
      await migrator.migrate(uid, remote);
      final sent = remote.upserts;
      await local.upsert(bad);
      expect(await migrator.migrate(uid, remote), isNull);
      expect(remote.upserts, sent);
    });
  });

  test('a run that stops part-way leaves only unconfirmed links, so the '
      'next account cannot receive ones this account already has', () async {
    for (var i = 0; i < 23; i++) {
      await local.upsert(_bookmark('n$i', DateTime.utc(2026, 3, 1, 0, i)));
    }
    // 25 guest links; the 21st upload fails (a second batch never confirms).
    final failing = _FailingAfterRepository(remoteStore, 20);

    final result = await migrator.migrate(uid, failing);

    expect(result?.failureOrNull, isA<Offline>());
    expect(remoteStore.snapshot, hasLength(20));
    final left = {for (final b in local.snapshot) b.id};
    expect(left, hasLength(5));
    expect(
      remoteStore.snapshot.where((b) => left.contains(b.id)),
      isEmpty,
      reason: 'every link the account has is gone from the guest store',
    );
  });

  test(
    'a run whose session the app stopped wanting confirms nothing',
    () async {
      remote.gate = Completer<void>();
      var wanted = true;

      final run = migrator.migrate(uid, remote, isCurrent: () => wanted);
      await pumpEventQueue();
      wanted = false;
      remote.gate!.complete();
      final result = await run;

      expect(result?.failureOrNull, isA<Unauthenticated>());
      expect(local.snapshot, hasLength(2));
    },
  );
}

/// Refuses upserts of [ids] at once with [PermissionDenied].
class _RefusingRepository extends InMemoryBookmarkRepository {
  _RefusingRepository(this.ids);
  final Set<String> ids;

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async =>
      ids.contains(bookmark.id)
      ? const Result.err(PermissionDenied('rules'))
      : super.upsert(bookmark);
}

/// Stores into [inner] but fails every upsert after the first [allowed].
class _FailingAfterRepository extends CountingRepository {
  _FailingAfterRepository(super.inner, this.allowed);
  final int allowed;

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async {
    if (upserts >= allowed) {
      upserts++;
      return const Result.err(Offline('down'));
    }
    return super.upsert(bookmark);
  }
}
