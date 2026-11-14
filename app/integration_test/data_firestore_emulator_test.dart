// FirestoreBookmarkRepository and SignOutSafely against the Firebase
// emulators with the real security rules. It lives in the app because a
// package has no runner for integration tests. Run with
// tool/data_integration_test.sh (DEVICE=<simulator or emulator id>; on an
// Android emulator also EMULATOR_HOST=10.0.2.2). macOS debug builds without a
// team lack the keychain entitlement FirebaseAuth needs (error -34018).

import 'dart:async';

import 'package:bookmark_app/di/session_host.dart' show SessionState;
import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:core/core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _host = String.fromEnvironment(
  'EMULATOR_HOST',
  defaultValue: 'localhost',
);
const _firestorePort = 8080;
const _authPort = 9099;
const _password = 'password-123';

/// Well-formed demo options: the iOS/macOS SDK aborts on a malformed app id
/// or API key, and the emulators accept any.
FirebaseOptions get _options {
  final apple =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;
  return FirebaseOptions(
    apiKey: 'AIzaSyDemoKeyDemoKeyDemoKeyDemoKey00000',
    appId: '1:000000000000:${apple ? 'ios' : 'android'}:0000000000000000',
    messagingSenderId: '000000000000',
    projectId: 'demo-bookmark',
    iosBundleId: apple ? 'dev.bookmarkinbox.app' : null,
  );
}

String _url(String slug) => 'https://example.com/$slug';

/// Document id the rules accept (SHA-256 hex of the normalised URL).
String _id(String slug) => bookmarkIdFor(_url(slug));

Bookmark _bookmark(String slug, DateTime createdAt, {String? url}) {
  final u = url ?? _url(slug);
  return Bookmark(
    id: bookmarkIdFor(u),
    url: u,
    normalizedUrl: u,
    source: BookmarkSource.web,
    metadataStatus: MetadataStatus.pending,
    status: BookmarkStatus.unread,
    createdAt: createdAt,
    updatedAt: createdAt,
    savedFrom: SavedFrom.add,
  );
}

/// [AuthRepository] over the emulator's FirebaseAuth (sign-out only).
class _EmulatorAuth implements AuthRepository {
  @override
  AuthState get currentState {
    final user = FirebaseAuth.instance.currentUser;
    return user == null ? const SignedOut() : SignedIn(AuthUser(uid: user.uid));
  }

  @override
  Stream<AuthState> watchAuthState() =>
      FirebaseAuth.instance.authStateChanges().map((_) => currentState);

  @override
  Future<Result<AuthUser>> signInWithGoogle() async =>
      const Result.err(Unknown('not used'));

  @override
  Future<Result<void>> signOut() async {
    await FirebaseAuth.instance.signOut();
    return const Result.ok(null);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late FirebaseFirestore firestore;
  late String uid;
  late FirestoreBookmarkRepository repo;
  late SharedPreferencesPendingDeletesStore deletes;
  final stamp = DateTime.now().microsecondsSinceEpoch;
  final email = 'owner-$stamp@example.com';
  final otherEmail = 'other-$stamp@example.com';
  late String otherUid;
  final marks = SharedPreferencesUnsyncedAccountsStore();

  Future<void> signInOwner() async {
    if (FirebaseAuth.instance.currentUser?.uid == uid) return;
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: _password,
    );
  }

  /// Server truth for the owner's bookmarks.
  Future<Map<String, Map<String, dynamic>>> serverDocs() async {
    final snap = await firestore
        .collection('users/$uid/bookmarks')
        .get(const GetOptions(source: Source.server));
    return {for (final d in snap.docs) d.id: d.data()};
  }

  setUpAll(() async {
    await Firebase.initializeApp(options: _options);
    await FirebaseAuth.instance.useAuthEmulator(_host, _authPort);
    firestore = FirebaseFirestore.instance;
    FirestoreBootstrap.configure(
      firestore,
      emulatorHost: _host,
      emulatorPort: _firestorePort,
    );
    final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: email,
      password: _password,
    );
    uid = cred.user!.uid;
    final other = await FirebaseAuth.instance.createUserWithEmailAndPassword(
      email: otherEmail,
      password: _password,
    );
    otherUid = other.user!.uid;
    await FirebaseAuth.instance.signOut();
  });

  setUp(() async {
    await signInOwner();
    deletes = SharedPreferencesPendingDeletesStore();
    for (final id in await deletes.idsFor(uid)) {
      await deletes.remove(uid, id);
    }
    for (final marked in await marks.load()) {
      await marks.remove(marked);
    }
    repo = FirestoreBookmarkRepository(firestore, uid, pendingDeletes: deletes);
  });

  tearDownAll(() async {
    await FirebaseAuth.instance.signOut();
  });

  tearDown(() async {
    await firestore.enableNetwork();
    await signInOwner();
    final cleanup = FirestoreBookmarkRepository(firestore, uid);
    await cleanup.waitForPendingWrites();
    for (final id in (await serverDocs()).keys) {
      await cleanup.delete(id);
    }
    await cleanup.waitForPendingWrites();
  });

  testWidgets('upsert, list newest first, dedupe keeps createdAt', (_) async {
    final t = DateTime.utc(2026, 11, 14, 10);
    expect((await repo.upsert(_bookmark('old', t))).isOk, isTrue);
    expect(
      (await repo.upsert(_bookmark('new', t.add(const Duration(hours: 1)))))
          .isOk,
      isTrue,
    );
    await repo.upsert(_bookmark('old', t.add(const Duration(days: 1))));

    final page = (await repo.fetchPage()).valueOrNull!;
    expect(page.items.map((b) => b.id), [_id('new'), _id('old')]);
    expect(page.items.last.createdAt, t);
    expect(page.items.last.updatedAt.isAfter(t), isTrue);
  });

  testWidgets('applyMetadata fills null fields only', (_) async {
    final t = DateTime.utc(2026, 11, 14, 10);
    await repo.upsert(_bookmark('m', t));
    await repo.applyMetadata(
      id: _id('m'),
      patch: const MetadataPatch(
        status: MetadataStatus.partial,
        attempts: 1,
        title: 'First',
      ),
    );
    await repo.applyMetadata(
      id: _id('m'),
      patch: const MetadataPatch(
        status: MetadataStatus.complete,
        attempts: 2,
        title: 'Second',
        siteName: 'Site',
      ),
    );
    final b = (await repo.fetchPage()).valueOrNull!.items.single;
    expect(b.title, 'First');
    expect(b.siteName, 'Site');
    expect(b.metadataStatus, MetadataStatus.complete);
    expect(b.metadataAttempts, 2);
  });

  testWidgets('favourite, status and tags pass the rules, clear by removing '
      'the field, and survive a re-save', (_) async {
    final t = DateTime.utc(2026, 11, 14, 10);
    final b = _bookmark('flags', t);
    await repo.upsert(b);
    final maxTags = [for (var i = 0; i < 20; i++) '$i'.padLeft(40, '漢')];
    expect((await repo.setFavorite(b.id, true)).isOk, isTrue);
    expect((await repo.setTags(b.id, maxTags)).isOk, isTrue);
    expect((await repo.setStatus(b.id, BookmarkStatus.archived)).isOk, isTrue);
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
    expect((await repo.rejectedAmong([b.id])).valueOrNull, isEmpty);
    var doc = (await serverDocs())[b.id]!;
    expect(doc['isFavorite'], isTrue);
    expect(doc['tags'], maxTags);
    expect(doc['status'], 'archived');
    expect((doc['createdAt'] as Timestamp).toDate().toUtc(), t);

    // Saving the same link again keeps all three.
    final again = await repo.upsert(
      _bookmark('flags', t.add(const Duration(days: 1))),
    );
    expect(again.valueOrNull!.isFavorite, isTrue);
    expect(again.valueOrNull!.tags, maxTags);
    expect(again.valueOrNull!.status, BookmarkStatus.archived);

    expect((await repo.setFavorite(b.id, false)).isOk, isTrue);
    expect((await repo.setTags(b.id, const [])).isOk, isTrue);
    expect((await repo.setStatus(b.id, BookmarkStatus.unread)).isOk, isTrue);
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
    doc = (await serverDocs())[b.id]!;
    expect(doc.containsKey('isFavorite'), isFalse);
    expect(doc.containsKey('tags'), isFalse);
    expect(doc['status'], 'unread');
    expect((await repo.fetchPage()).valueOrNull!.items.single.createdAt, t);
  });

  testWidgets('a setter on a document missing from the cache reads the '
      'server; a missing id is NotFound', (_) async {
    final b = _bookmark('setter-uncached', DateTime.utc(2026, 11, 14, 10));
    await repo.upsert(b);
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
    await FirestoreBootstrap.clearLocalCache(firestore);
    final fresh = FirestoreBookmarkRepository(firestore, uid);
    expect((await fresh.setTags(b.id, ['server'])).isOk, isTrue);
    expect((await fresh.waitForPendingWrites()).isOk, isTrue);
    expect((await serverDocs())[b.id]!['tags'], ['server']);
    expect(
      (await fresh.setFavorite(_id('never-saved'), true)).failureOrNull,
      isA<NotFound>(),
    );
  });

  testWidgets('an offline favourite change returns at once and counts as '
      'unsynced until it reaches the server', (_) async {
    final b = _bookmark('offline-flag', DateTime.utc(2026, 11, 14, 10));
    await repo.upsert(b);
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
    expect((await repo.countUnsynced()).valueOrNull, 0);

    await firestore.disableNetwork();
    final watch = Stopwatch()..start();
    expect((await repo.setFavorite(b.id, true)).isOk, isTrue);
    watch.stop();
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    expect((await repo.countUnsynced()).valueOrNull, 1);

    await firestore.enableNetwork();
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
    expect((await repo.countUnsynced()).valueOrNull, 0);
    expect((await serverDocs())[b.id]!['isFavorite'], isTrue);
  });

  testWidgets('delete, restore and pending-write flush', (_) async {
    final b = _bookmark('r', DateTime.utc(2026, 11, 14, 10));
    await repo.upsert(b);
    expect((await repo.delete(b.id)).isOk, isTrue);
    expect((await repo.delete(b.id)).isOk, isTrue);
    expect((await repo.restore(b)).isOk, isTrue);
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
    expect((await repo.fetchPage()).valueOrNull!.items.single, b);
  });

  testWidgets('watchBookmarks emits a local write', (_) async {
    final stream = repo.watchBookmarks();
    final expectation = expectLater(
      stream,
      emitsThrough(
        predicate<List<Bookmark>>((l) => l.any((b) => b.id == _id('w'))),
      ),
    );
    await repo.upsert(_bookmark('w', DateTime.utc(2026, 11, 14, 10)));
    await expectation;
  });

  testWidgets('security rules: another user is denied', (_) async {
    await repo.upsert(_bookmark('mine', DateTime.utc(2026, 11, 14, 10)));
    final intruder = FirestoreBookmarkRepository(firestore, 'someone-else');
    final read = await intruder.fetchPage();
    expect(read.failureOrNull, isA<PermissionDenied>());
    final write = await intruder.upsert(
      _bookmark('x', DateTime.utc(2026, 11, 14, 10)),
    );
    expect(write.failureOrNull, isA<PermissionDenied>());
  });

  testWidgets('a save while the server is unreachable returns at once', (
    _,
  ) async {
    await firestore.disableNetwork();
    final watch = Stopwatch()..start();
    final r = await repo.upsert(_bookmark('fast', DateTime.utc(2026)));
    watch.stop();
    expect(r.isOk, isTrue);
    // At most the local write grace (2s); never a server read.
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });

  testWidgets('re-saving a document missing from the local cache keeps the '
      "server's createdAt and metadata; the cleared instance is reusable", (
    _,
  ) async {
    final t = DateTime.utc(2026, 11, 14, 10);
    await repo.upsert(_bookmark('uncached', t));
    await repo.applyMetadata(
      id: _id('uncached'),
      patch: const MetadataPatch(
        status: MetadataStatus.complete,
        attempts: 1,
        title: 'Server Title',
      ),
    );
    expect((await repo.waitForPendingWrites()).isOk, isTrue);

    // Drop the local cache (what a sign-out does), then use the same
    // instance again.
    await FirestoreBootstrap.clearLocalCache(firestore);
    final fresh = FirestoreBookmarkRepository(firestore, uid);
    final later = t.add(const Duration(days: 2));
    final r = await fresh.upsert(_bookmark('uncached', later));
    expect(r.failureOrNull, isNull);
    expect(r.valueOrNull!.createdAt, t);
    expect(r.valueOrNull!.title, 'Server Title');
    expect((await fresh.waitForPendingWrites()).isOk, isTrue);

    final doc = (await serverDocs())[_id('uncached')]!;
    expect((doc['createdAt'] as Timestamp).toDate().toUtc(), t);
    expect(doc['title'], 'Server Title');
    expect((doc['updatedAt'] as Timestamp).toDate().isAfter(t), isTrue);
  });

  testWidgets('open question (i): Firestore resolves waitForPendingWrites '
      'for a write the rules rejected; the repository reports it', (_) async {
    final tooLong = 'https://example.com/${'a' * 2100}';
    final bad = _bookmark('bad', DateTime.utc(2026), url: tooLong);

    await firestore.disableNetwork();
    // Offline: the write is queued locally and reported as saved.
    expect((await repo.upsert(bad)).isOk, isTrue);
    await firestore.enableNetwork();

    // Firestore itself does not fail: the rejected write counts as done.
    await firestore.waitForPendingWrites().timeout(const Duration(seconds: 10));
    expect((await serverDocs()).containsKey(bad.id), isFalse);

    // The repository surfaces the rejection once, so guest migration never
    // deletes a local copy the server refused.
    final verdict = await repo.waitForPendingWrites();
    expect(verdict.failureOrNull, isA<PermissionDenied>());
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
  });

  testWidgets('control: clearing the cache after signing out deletes a save '
      'that never reached the server', (_) async {
    await firestore.disableNetwork();
    expect(
      (await repo.upsert(_bookmark('lost', DateTime.utc(2026)))).isOk,
      isTrue,
    );
    await FirebaseAuth.instance.signOut();
    await FirestoreBootstrap.clearLocalCache(firestore);

    await signInOwner();
    final after = FirestoreBookmarkRepository(firestore, uid);
    expect((await after.waitForPendingWrites()).isOk, isTrue);
    expect((await serverDocs()).containsKey(_id('lost')), isFalse);
  });

  testWidgets('finding 1: an offline save survives a confirmed sign-out in '
      'the queue and uploads on the next sign-in', (_) async {
    final queue = InMemoryPendingQueue();
    final b = _bookmark('offline', DateTime.utc(2026, 11, 14, 9));

    await firestore.disableNetwork();
    expect((await repo.upsert(b)).isOk, isTrue);

    SignOutSafely signOut(FirestoreBookmarkRepository r) => SignOutSafely(
      auth: _EmulatorAuth(),
      queue: queue,
      repository: r,
      unsynced: r,
      clearLocalCache: () => FirestoreBootstrap.clearLocalCache(firestore),
    );

    final warned = await signOut(repo)(uid: uid);
    expect(warned.valueOrNull, isA<NeedsConfirmation>());
    expect((warned.valueOrNull! as NeedsConfirmation).unsyncedCount, 1);
    expect(FirebaseAuth.instance.currentUser, isNotNull);

    final forced = await signOut(repo)(uid: uid, force: true);
    expect(forced.valueOrNull, isA<SignedOutCleanly>());
    expect(FirebaseAuth.instance.currentUser, isNull);
    final entry = queue.entries.single;
    expect(entry.url, b.url);
    expect(entry.uid, uid);

    // Same account signs in again (the cleared instance is fresh and
    // online). Everything Firestore itself still had for it is flushed
    // first: the save must not be on the server yet, or the cache clear
    // failed and the pending write survived in it.
    await signInOwner();
    final again = FirestoreBookmarkRepository(firestore, uid);
    expect((await again.waitForPendingWrites()).isOk, isTrue);
    expect(
      (await serverDocs()).containsKey(b.id),
      isFalse,
      reason: 'the cleared cache must not have kept the pending write',
    );
    // Now the queue flushes into it.
    final flushed = await FlushPendingShares(
      queue: queue,
      save: SaveBookmark(
        repository: again,
        metadata: FakeMetadataFetcher(),
        fetchMetadata: false,
      ),
    )(uid);
    expect(flushed.valueOrNull, 1);
    expect((await again.waitForPendingWrites()).isOk, isTrue);
    expect(queue.entries, isEmpty);
    final doc = (await serverDocs())[b.id];
    expect(doc, isNotNull);
    expect(doc!['url'], b.url);
  });

  testWidgets('finding 1 (second review): account A signed out by an auth '
      "error keeps its unsent write through B's confirmed sign-out, and it "
      'uploads when A returns', (_) async {
    final session = SessionState(
      _EmulatorAuth(),
      onUnconfirmedSignOut: (u) => unawaited(marks.add(u)),
    );
    addTearDown(session.dispose);
    final b = _bookmark('revoked', DateTime.utc(2026, 11, 14, 8));
    var clears = 0;

    await firestore.disableNetwork();
    expect((await repo.upsert(b)).isOk, isTrue);

    // Not a confirmed sign-out: A's write stays in Firestore's cache.
    await FirebaseAuth.instance.signOut();
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!(await marks.load()).contains(uid)) {
      if (DateTime.now().isAfter(deadline)) fail('A was never marked');
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    await firestore.enableNetwork();

    // B signs in on the same device and confirms a sign-out.
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: otherEmail,
      password: _password,
    );
    final repoB = FirestoreBookmarkRepository(firestore, otherUid);
    final outB = await SignOutSafely(
      auth: session.confirmedSignOutAuth(_EmulatorAuth(), otherUid),
      queue: InMemoryPendingQueue(),
      repository: repoB,
      unsynced: repoB,
      unsyncedAccounts: marks,
      clearLocalCache: () async {
        clears++;
        await FirestoreBootstrap.clearLocalCache(firestore);
      },
    )(uid: otherUid);
    expect(outB.valueOrNull, isA<SignedOutCleanly>());
    expect(FirebaseAuth.instance.currentUser, isNull);
    expect(clears, 0, reason: "A's unsent write lives only in the cache");
    expect(await marks.load(), {uid});

    // A returns: Firestore sends the write it kept; settling unmarks A.
    await signInOwner();
    final again = FirestoreBookmarkRepository(firestore, uid);
    final settled = await SettleSignedInAccount(
      repository: again,
      accounts: marks,
      unsynced: again,
    )(uid);
    expect(settled.isOk, isTrue);
    expect(await marks.load(), isEmpty);
    final doc = (await serverDocs())[b.id];
    expect(doc, isNotNull, reason: "A's unsent write was lost");
    expect(doc!['url'], b.url);
  });

  testWidgets('finding 5: a delete made offline survives a confirmed '
      'sign-out (cache cleared) and is replayed at the next sign-in', (
    _,
  ) async {
    final b = _bookmark('deleted-offline', DateTime.utc(2026, 11, 14, 7));
    expect((await repo.upsert(b)).isOk, isTrue);
    expect((await repo.waitForPendingWrites()).isOk, isTrue);
    expect((await serverDocs()).containsKey(b.id), isTrue);

    await firestore.disableNetwork();
    expect((await repo.delete(b.id)).isOk, isTrue);
    expect(await deletes.idsFor(uid), {b.id});
    final queue = InMemoryPendingQueue();
    final warned = await SignOutSafely(
      auth: _EmulatorAuth(),
      queue: queue,
      repository: repo,
      unsynced: repo,
    )(uid: uid);
    expect((warned.valueOrNull! as NeedsConfirmation).unsyncedCount, 1);

    final out = await SignOutSafely(
      auth: _EmulatorAuth(),
      queue: queue,
      repository: repo,
      unsynced: repo,
      clearLocalCache: () => FirestoreBootstrap.clearLocalCache(firestore),
    )(uid: uid, force: true);
    expect(out.valueOrNull, isA<SignedOutCleanly>());
    await firestore.enableNetwork();

    // The clear dropped the delete; the record survived it.
    await signInOwner();
    final again = FirestoreBookmarkRepository(
      firestore,
      uid,
      pendingDeletes: deletes,
    );
    expect((await again.waitForPendingWrites()).isOk, isTrue);
    expect((await serverDocs()).containsKey(b.id), isTrue);
    expect(await deletes.idsFor(uid), {b.id});

    final settled = await SettleSignedInAccount(
      repository: again,
      accounts: marks,
      unsynced: again,
    )(uid);
    expect(settled.isOk, isTrue);
    expect((await again.waitForPendingWrites()).isOk, isTrue);
    expect((await serverDocs()).containsKey(b.id), isFalse);
    expect(await deletes.idsFor(uid), isEmpty);
  });
}
