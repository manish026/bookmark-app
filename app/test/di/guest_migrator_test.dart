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
    migrator = GuestMigrator(
      local: local,
      auth: auth,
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
}
