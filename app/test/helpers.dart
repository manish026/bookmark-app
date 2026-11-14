import 'dart:async';

import 'package:bookmark_app/app.dart';
import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/share/share_intake.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:flutter_test/flutter_test.dart';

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
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) => _inner.waitForPendingWrites(timeout: timeout);

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) =>
      _inner.watchBookmarks(limit: limit);
}

/// Fakes for the whole app. The repository factory throws if it is ever
/// called while the given uid is not signed in.
class Harness {
  Harness({AuthState initialState = const SignedOut(), String? initialShare})
    : auth = FakeAuthRepository(initialState: initialState),
      intake = FakeShareIntake(initial: initialShare);

  final FakeAuthRepository auth;
  final FakeShareIntake intake;
  final queue = InMemoryPendingQueue();
  final store = InMemoryBookmarkRepository();
  late final repo = CountingRepository(store);
  final fetcher = FakeMetadataFetcher();

  /// Every uid the repository factory was called for.
  final factoryCalls = <String>[];

  /// How many times the app asked to clear the local Firestore cache.
  int clearCacheCalls = 0;

  /// Makes the cache-clear callback fail, as a broken Firestore would.
  bool clearCacheFails = false;

  static const user = FakeAuthRepository.defaultUser;
  static const signedIn = SignedIn(user);

  AppDependencies deps({
    bool enrichmentEnabled = false,
    bool fetchMetadata = true,
  }) => AppDependencies(
    authRepository: auth,
    pendingQueue: queue,
    metadataFetcher: fetcher,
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
    clearLocalCache: () async {
      clearCacheCalls++;
      if (clearCacheFails) throw StateError('clear failed');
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

  Future<void> share(WidgetTester tester, String url) async {
    intake.controller.add(url);
    await settle(tester);
  }

  Future<void> dispose() async {
    await intake.controller.close();
    await auth.dispose();
  }
}
