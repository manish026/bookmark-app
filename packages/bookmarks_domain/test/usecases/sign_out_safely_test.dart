import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:test/test.dart';

import '../support.dart';

void main() {
  late FakeAuthRepository auth;
  late InMemoryPendingQueue queue;
  late PendingWritesRepository repo;
  late int clears;
  late List<String> events;

  setUp(() {
    auth = FakeAuthRepository(
      initialState: const SignedIn(FakeAuthRepository.defaultUser),
    );
    queue = InMemoryPendingQueue();
    repo = PendingWritesRepository();
    clears = 0;
    events = [];
  });

  /// Saves queued shares into [repo], as the app's flush does.
  Future<Result<int>> flushIntoRepo(String uid) => FlushPendingShares(
    queue: queue,
    save: SaveBookmark(
      repository: repo,
      metadata: FakeMetadataFetcher(),
      now: () => t0,
      fetchMetadata: false,
    ),
  )(uid);

  SignOutSafely make({
    bool withRepo = true,
    bool withUnsynced = true,
    bool withFlush = true,
  }) {
    repo.onExport = () => events.add('export');
    return SignOutSafely(
      auth: _RecordingAuth(auth, events),
      queue: queue,
      repository: withRepo ? repo : null,
      unsynced: withRepo && withUnsynced ? repo : null,
      flushPending: withRepo && withFlush ? flushIntoRepo : null,
      clearLocalCache: () async {
        clears++;
        events.add('clear');
        // A real cache clear deletes every write the server never received.
        repo.clearLocalCache();
      },
    );
  }

  test('clean sign-out when nothing is unsynced clears the cache', () async {
    final r = await make()(uid: 'u1');
    expect(r.valueOrNull, isA<SignedOutCleanly>());
    expect(auth.signOutCalls, 1);
    expect(clears, 1);
    expect(events, ['export', 'signOut', 'clear']);
  });

  test('works without a repository', () async {
    final r = await make(withRepo: false)(uid: 'u1');
    expect(r.valueOrNull, isA<SignedOutCleanly>());
    expect(clears, 1);
  });

  test('online: a drained inbox share is saved, so no warning', () async {
    queue.nativeInbox = [share('https://a.com/', uid: 'u1')];
    final r = await make()(uid: 'u1');
    expect(r.valueOrNull, isA<SignedOutCleanly>());
    expect(repo.snapshot.single.url, 'https://a.com/');
    expect(queue.entries, isEmpty);
  });

  test(
    'drains the native inbox and warns about entries it cannot save',
    () async {
      repo.upsertFailure = const Offline();
      queue.nativeInbox = [share('https://a.com/', uid: 'u1')];
      final r = await make()(uid: 'u1');
      expect(queue.drainCalls, greaterThanOrEqualTo(1));
      final outcome = r.valueOrNull;
      expect(outcome, isA<NeedsConfirmation>());
      expect((outcome! as NeedsConfirmation).unsyncedCount, 1);
      expect(auth.signOutCalls, 0);
    },
  );

  test('without a flush callback queued entries still warn', () async {
    queue.nativeInbox = [share('https://a.com/', uid: 'u1')];
    final r = await make(withFlush: false)(uid: 'u1');
    expect((r.valueOrNull! as NeedsConfirmation).unsyncedCount, 1);
  });

  test('offline: queued shares are not saved before counting', () async {
    repo.offline = true;
    await repo.upsert(bookmark('https://pending.com/'));
    await queue.enqueue(share('https://a.com/', uid: 'u1'));
    final r = await make()(uid: 'u1');
    expect((r.valueOrNull! as NeedsConfirmation).unsyncedCount, 2);
    expect(repo.snapshot.map((b) => b.url), ['https://pending.com/']);
  });

  test('queued entries need confirmation, counting only this uid', () async {
    repo.upsertFailure = const Offline();
    await queue.enqueue(share('https://a.com/', uid: 'u1'));
    await queue.enqueue(share('https://b.com/', uid: 'u1'));
    await queue.enqueue(share('https://c.com/', uid: 'u2'));
    final r = await make()(uid: 'u1');
    expect((r.valueOrNull! as NeedsConfirmation).unsyncedCount, 2);
    expect(auth.signOutCalls, 0);
  });

  test('the warning counts the real number of unsynced writes plus queued '
      'entries', () async {
    repo.offline = true;
    await repo.upsert(bookmark('https://one.com/'));
    await repo.upsert(bookmark('https://two.com/'));
    await repo.upsert(bookmark('https://three.com/'));
    await queue.enqueue(share('https://q.com/', uid: 'u1'));
    final r = await make()(uid: 'u1');
    expect((r.valueOrNull! as NeedsConfirmation).unsyncedCount, 4);
    expect(auth.signOutCalls, 0);
    expect(clears, 0);
  });

  test('force signs out despite leftovers and keeps them queued', () async {
    await queue.enqueue(share('https://a.com/', uid: 'u1'));
    final r = await make()(uid: 'u1', force: true);
    expect(r.valueOrNull, isA<SignedOutCleanly>());
    expect(auth.signOutCalls, 1);
    expect(await queue.countFor('u1'), 1);
  });

  test('force copies unsent writes into the queue before signing out and '
      'clearing, so the clear cannot lose them', () async {
    repo.offline = true;
    await repo.upsert(bookmark('https://unsent.com/'));
    final r = await make()(uid: 'u1', force: true);
    expect(r.valueOrNull, isA<SignedOutCleanly>());
    expect(events, ['export', 'signOut', 'clear']);
    // The clear dropped the unsent write from the store...
    expect(repo.snapshot, isEmpty);
    // ...but it survives in the queue, tagged to its account.
    final entry = queue.entries.single;
    expect(entry.url, 'https://unsent.com/');
    expect(entry.uid, 'u1');
    expect(entry.savedFrom, SavedFrom.add);
  });

  test('a queued export uploads on the next sign-in of that account', () async {
    repo.offline = true;
    await repo.upsert(bookmark('https://unsent.com/'));
    await make()(uid: 'u1', force: true);
    expect(repo.snapshot, isEmpty);

    repo.offline = false;
    final saved = await flushIntoRepo('u1');
    expect(saved.valueOrNull, 1);
    expect(repo.snapshot.single.url, 'https://unsent.com/');
    expect(queue.entries, isEmpty);
  });

  test('if the export fails the cache is not cleared, so the unsent writes '
      'survive', () async {
    repo
      ..offline = true
      ..exportFailure = const Unknown('disk full');
    await repo.upsert(bookmark('https://unsent.com/'));
    final r = await make()(uid: 'u1', force: true);
    expect(r.valueOrNull, isA<SignedOutCleanly>());
    expect(auth.signOutCalls, 1);
    expect(clears, 0);
    expect(repo.snapshot.single.url, 'https://unsent.com/');
  });

  test('if the unsynced count cannot be read the user is warned and the '
      'cache is kept', () async {
    repo
      ..offline = true
      ..countFailure = const Unknown('cache unreadable');
    await repo.upsert(bookmark('https://unsent.com/'));
    final r = await make()(uid: 'u1');
    expect((r.valueOrNull! as NeedsConfirmation).unsyncedCount, 0);
    expect(auth.signOutCalls, 0);
  });

  test('offline without a way to list unsynced writes: warns, and a forced '
      'sign-out keeps the cache', () async {
    repo.offline = true;
    await repo.upsert(bookmark('https://unsent.com/'));
    final warned = await make(withUnsynced: false)(uid: 'u1');
    expect(warned.valueOrNull, isA<NeedsConfirmation>());

    final forced = await make(withUnsynced: false)(uid: 'u1', force: true);
    expect(forced.valueOrNull, isA<SignedOutCleanly>());
    expect(clears, 0);
    expect(repo.snapshot, isNotEmpty);
  });

  test('a failed sign-out exports but never clears the cache', () async {
    auth.signOutResult = const Err(Unknown('boom'));
    final r = await make()(uid: 'u1');
    expect(r.failureOrNull, const Unknown('boom'));
    expect(clears, 0);
  });

  group("another account's unsent writes (finding 1)", () {
    late InMemoryUnsyncedAccountsStore marked;

    setUp(() => marked = InMemoryUnsyncedAccountsStore());

    SignOutSafely withMarkers() {
      repo.onExport = () => events.add('export');
      return SignOutSafely(
        auth: _RecordingAuth(auth, events),
        queue: queue,
        repository: repo,
        unsynced: repo,
        flushPending: flushIntoRepo,
        unsyncedAccounts: marked,
        clearLocalCache: () async {
          clears++;
          events.add('clear');
          repo.clearLocalCache();
        },
      );
    }

    test('while another account is marked, a confirmed sign-out still '
        'exports and signs out but never clears the cache', () async {
      marked.uids.add('account-a');
      repo.offline = true;
      await repo.upsert(bookmark('https://mine.com/'));

      final r = await withMarkers()(uid: 'u1', force: true);

      expect(r.valueOrNull, isA<SignedOutCleanly>());
      expect(events, ['export', 'signOut']);
      expect(clears, 0);
      expect(queue.entries.single.uid, 'u1');
      expect(marked.uids, {'account-a'});
    });

    test("the signing-out account's own marker does not block the clear and "
        'is dropped once its writes were exported', () async {
      marked.uids.add('u1');

      final r = await withMarkers()(uid: 'u1');

      expect(r.valueOrNull, isA<SignedOutCleanly>());
      expect(clears, 1);
      expect(marked.uids, isEmpty);
    });

    test('a failed export keeps the cache and marks the account, so a later '
        "account's sign-out cannot clear its writes either", () async {
      repo
        ..offline = true
        ..exportFailure = const Unknown('disk full');
      await repo.upsert(bookmark('https://unsent.com/'));

      await withMarkers()(uid: 'u1', force: true);

      expect(clears, 0);
      expect(marked.uids, {'u1'});
    });

    test('a failed sign-out marks nothing', () async {
      auth.signOutResult = const Err(Unknown('boom'));
      repo.exportFailure = const Unknown('disk full');
      await withMarkers()(uid: 'u1', force: true);
      expect(marked.uids, isEmpty);
    });
  });

  group('flush wait (finding 7)', () {
    test('with unsynced changes counted in the cache, the flush waits only '
        'briefly before warning', () async {
      repo.offline = true;
      await repo.upsert(bookmark('https://unsent.com/'));

      final r = await make()(uid: 'u1');

      expect(r.valueOrNull, isA<NeedsConfirmation>());
      expect(repo.waitTimeouts, [SignOutSafely.shortFlushWait]);
      expect(
        SignOutSafely.shortFlushWait,
        lessThanOrEqualTo(const Duration(seconds: 2)),
      );
    });

    test('with nothing counted, the flush gets the normal wait', () async {
      await make()(uid: 'u1');
      expect(repo.waitTimeouts, [const Duration(seconds: 10)]);
    });
  });

  test('an unconfirmed delete counts as an unsynced change', () async {
    final b = bookmark('https://gone.com/');
    await repo.upsert(b);
    repo.offline = true;
    await repo.delete(b.id);

    final r = await make()(uid: 'u1');

    expect((r.valueOrNull! as NeedsConfirmation).unsyncedCount, 1);
  });

  test('a failing cache clear still reports a clean sign-out', () async {
    final failing = SignOutSafely(
      auth: auth,
      queue: queue,
      repository: repo,
      unsynced: repo,
      clearLocalCache: () async => throw StateError('clear failed'),
    );
    final r = await failing(uid: 'u1');
    expect(r.valueOrNull, isA<SignedOutCleanly>());
  });
}

/// Records the order of export, sign-out and clear.
class _RecordingAuth implements AuthRepository {
  _RecordingAuth(this._inner, this._events);

  final FakeAuthRepository _inner;
  final List<String> _events;

  @override
  AuthState get currentState => _inner.currentState;

  @override
  Stream<AuthState> watchAuthState() => _inner.watchAuthState();

  @override
  Future<Result<AuthUser>> signInWithGoogle() => _inner.signInWithGoogle();

  @override
  Future<Result<void>> signOut() {
    _events.add('signOut');
    return _inner.signOut();
  }
}
