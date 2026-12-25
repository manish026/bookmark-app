import 'dart:async';

import 'package:bookmark_app/app.dart';
import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/share/share_intake.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// [ShareIntake] driven by the test.
class FakeShareIntake implements ShareIntake {
  FakeShareIntake({this.initial});

  String? initial;

  // Lives for the test; closed in [Harness.dispose].
  // ignore: close_sinks
  final controller = StreamController<String>.broadcast();

  @override
  Future<String?> getInitialShare() async {
    final value = initial;
    initial = null;
    return value;
  }

  @override
  Stream<String> get onShare => controller.stream;
}

/// [BookmarkRepository] wrapper that counts upserts.
class CountingRepository implements BookmarkRepository {
  CountingRepository(this._inner);

  final BookmarkRepository _inner;
  int upserts = 0;

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) {
    upserts++;
    return _inner.upsert(bookmark);
  }

  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) => _inner.applyMetadata(id: id, patch: patch);

  @override
  Future<Result<void>> applySummary({
    required String id,
    required SummaryPatch patch,
  }) => _inner.applySummary(id: id, patch: patch);

  @override
  Future<Result<void>> setFavorite(String id, bool value) =>
      _inner.setFavorite(id, value);

  @override
  Future<Result<void>> setStatus(String id, BookmarkStatus status) =>
      _inner.setStatus(id, status);

  @override
  Future<Result<void>> setTags(String id, List<String> tags) =>
      _inner.setTags(id, tags);

  @override
  Future<Result<void>> delete(String id) => _inner.delete(id);

  @override
  Future<Result<BookmarkPage>> fetchPage({Object? cursor, int limit = 50}) =>
      _inner.fetchPage(cursor: cursor, limit: limit);

  @override
  Future<Result<List<Bookmark>>> findNeedingMetadata({
    int maxAttempts = 3,
    int limit = 10,
  }) => _inner.findNeedingMetadata(maxAttempts: maxAttempts, limit: limit);

  @override
  Future<Result<void>> restore(Bookmark bookmark) => _inner.restore(bookmark);

  @override
  Future<Result<Set<String>>> rejectedAmong(Iterable<String> ids) =>
      _inner.rejectedAmong(ids);

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) => _inner.waitForPendingWrites(timeout: timeout);

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) =>
      _inner.watchBookmarks(limit: limit);
}

/// [BookmarkRepository] whose [waitForPendingWrites] can be held open with
/// [gate], to observe what happens while a write confirmation is pending.
/// Lists unsent writes when its inner repository can.
class GatedRepository extends CountingRepository implements UnsyncedSaves {
  GatedRepository(super.inner);

  @override
  Future<Result<int>> countUnsynced() async => switch (_inner) {
    final UnsyncedSaves u => u.countUnsynced(),
    _ => const Result.ok(0),
  };

  @override
  Future<Result<int>> exportUnsyncedToQueue(
    PendingQueue queue, {
    required String uid,
  }) async => switch (_inner) {
    final UnsyncedSaves u => u.exportUnsyncedToQueue(queue, uid: uid),
    _ => const Result.ok(0),
  };

  @override
  Future<Result<int>> replayPendingDeletes() async => switch (_inner) {
    final UnsyncedSaves u => u.replayPendingDeletes(),
    _ => const Result.ok(0),
  };

  /// When set, [waitForPendingWrites] waits for it before answering.
  Completer<void>? gate;

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    await gate?.future;
    return super.waitForPendingWrites(timeout: timeout);
  }
}

/// [MetadataFetcher] over [inner] that can be held open with [gate].
class GatedFetcher implements MetadataFetcher {
  GatedFetcher(this.inner);

  final FakeMetadataFetcher inner;

  /// When set, every fetch waits for it.
  Completer<void>? gate;

  @override
  Future<Result<Metadata>> fetch(Uri url) async {
    await gate?.future;
    return inner.fetch(url);
  }
}

/// Fakes for the whole app. The repository factory throws if it is ever
/// called while the given uid is not signed in.
///
/// The sign-in prompt is off (dismissed forever) unless [prompt] is true, so
/// the modal prompt only appears in tests about it.
class Harness {
  Harness({
    AuthState initialState = const SignedOut(),
    String? initialShare,
    bool prompt = false,
  }) : auth = FakeAuthRepository(initialState: initialState),
       intake = FakeShareIntake(initial: initialShare),
       promptStore = InMemoryPromptStateStore(
         SignInPromptState(dismissedForever: !prompt),
       );

  final FakeAuthRepository auth;
  final FakeShareIntake intake;
  final InMemoryPromptStateStore promptStore;
  final queue = InMemoryPendingQueue();

  /// The signed-in account's data (shared by every uid in these tests),
  /// with Firestore-like pending writes while `offline`.
  final store = PendingWritesRepository();
  late final repo = GatedRepository(store);

  /// The guest store on this device.
  final localStore = InMemoryBookmarkRepository();
  late final local = CountingRepository(localStore);

  final fetcher = FakeMetadataFetcher();
  late final gatedFetcher = GatedFetcher(fetcher);

  /// Every uid the repository factory was called for.
  final factoryCalls = <String>[];

  /// How many times the app asked to clear the local Firestore cache.
  int clearCacheCalls = 0;

  /// Makes the cache-clear callback fail, as a broken Firestore would.
  bool clearCacheFails = false;

  /// When set, the cache clear waits for it, as a slow `clearPersistence`.
  Completer<void>? clearGate;

  /// Called when a cache clear starts.
  void Function()? onClearStart;

  /// Accounts marked as having unsent writes only in the cache.
  final unsyncedAccounts = InMemoryUnsyncedAccountsStore();

  /// Guest links the backend refused.
  final skippedGuestLinks = InMemorySkippedGuestLinksStore();

  static const user = FakeAuthRepository.defaultUser;
  static const signedIn = SignedIn(user);

  AppDependencies deps({
    bool enrichmentEnabled = false,
    bool fetchMetadata = true,
  }) => AppDependencies(
    authRepository: auth,
    pendingQueue: queue,
    metadataFetcher: gatedFetcher,
    localBookmarkRepository: local,
    promptStateStore: promptStore,
    bookmarkRepositoryFactory: (uid) {
      final state = auth.currentState;
      if (state is! SignedIn || state.user.uid != uid) {
        throw StateError('Repository requested for $uid while $state');
      }
      factoryCalls.add(uid);
      return repo;
    },
    shareIntake: intake,
    enrichmentEnabled: enrichmentEnabled,
    fetchMetadata: fetchMetadata,
    unsyncedAccountsStore: unsyncedAccounts,
    skippedGuestLinksStore: skippedGuestLinks,
    clearLocalCache: () async {
      onClearStart?.call();
      clearCacheCalls++;
      await clearGate?.future;
      if (clearCacheFails) throw StateError('clear failed');
      // Like Firestore's clearPersistence: unsent writes are gone.
      store.clearLocalCache();
    },
  );

  Future<void> pumpApp(
    WidgetTester tester, {
    bool enrichmentEnabled = false,
    bool fetchMetadata = true,
  }) async {
    await tester.pumpWidget(
      BookmarkApp(
        deps: deps(
          enrichmentEnabled: enrichmentEnabled,
          fetchMetadata: fetchMetadata,
        ),
      ),
    );
    await settle(tester);
  }

  /// Lets streams, futures and route transitions finish.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  /// Signs [user] in through the fake auth and waits for the new scope.
  Future<void> signIn(WidgetTester tester, [AuthUser user = user]) async {
    auth.emit(SignedIn(user));
    await settle(tester);
  }

  /// Signs out through the fake auth and waits for the guest scope.
  Future<void> signOut(WidgetTester tester) async {
    auth.emit(const SignedOut());
    await settle(tester);
  }

  /// Saves [url] through the Add sheet.
  Future<void> add(WidgetTester tester, String url) async {
    await tester.tap(find.text('Add'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), url);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  Future<void> share(WidgetTester tester, String url) async {
    intake.controller.add(url);
    await settle(tester);
  }

  Future<void> dispose() async {
    await intake.controller.close();
    await auth.dispose();
  }
}
