import 'package:bookmark_app/share/share_intake.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';

/// Builds the bookmark repository for one signed-in uid.
typedef BookmarkRepositoryFactory = BookmarkRepository Function(String uid);

/// Everything the app needs from the outside world. Production values come
/// from `bootstrap`; tests and e2e pass fakes.
class AppDependencies {
  /// Creates the dependency set as given.
  const AppDependencies({
    required this.authRepository,
    required this.pendingQueue,
    required this.metadataFetcher,
    required this.bookmarkRepositoryFactory,
    this.shareIntake,
    this.enrichmentEnabled = true,
  });

  /// Applies the platform rules: on web there is no share intake, no
  /// metadata fetching and no enrichment, and saves stay `pending` so a
  /// native client enriches them later (design 6.4, 6.5).
  factory AppDependencies.forPlatform({
    required bool isWeb,
    required AuthRepository authRepository,
    required PendingQueue pendingQueue,
    required MetadataFetcher Function() nativeMetadataFetcher,
    required BookmarkRepositoryFactory bookmarkRepositoryFactory,
    required ShareIntake Function() shareIntake,
  }) {
    if (!isWeb) {
      return AppDependencies(
        authRepository: authRepository,
        pendingQueue: pendingQueue,
        metadataFetcher: nativeMetadataFetcher(),
        bookmarkRepositoryFactory: bookmarkRepositoryFactory,
        shareIntake: shareIntake(),
      );
    }
    return AppDependencies(
      authRepository: authRepository,
      pendingQueue: pendingQueue,
      metadataFetcher: const _NoFetchMetadataFetcher(),
      bookmarkRepositoryFactory: (uid) =>
          _KeepPendingRepository(bookmarkRepositoryFactory(uid)),
      enrichmentEnabled: false,
    );
  }

  /// Session source; the only thing that decides who is signed in.
  final AuthRepository authRepository;

  /// Local queue for shares that cannot be saved yet.
  final PendingQueue pendingQueue;

  /// Link-preview fetcher.
  final MetadataFetcher metadataFetcher;

  /// Called only for a signed-in uid, inside the signed-in scope.
  final BookmarkRepositoryFactory bookmarkRepositoryFactory;

  /// Platform share sheet source; null where sharing into the app is not
  /// supported (web).
  final ShareIntake? shareIntake;

  /// Whether pending bookmarks are enriched in the background.
  final bool enrichmentEnabled;
}

/// Web: link previews cannot be fetched from the browser (CORS), so nothing
/// is requested.
class _NoFetchMetadataFetcher implements MetadataFetcher {
  const _NoFetchMetadataFetcher();

  @override
  Future<Result<Metadata>> fetch(Uri url) async =>
      const Result.err(MetadataUnavailable('Not fetched on web'));
}

/// Web: drops metadata patches so web saves stay `pending` until a native
/// client enriches them.
class _KeepPendingRepository implements BookmarkRepository {
  _KeepPendingRepository(this._inner);

  final BookmarkRepository _inner;

  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) async => const Result.ok(null);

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
  Future<Result<Bookmark>> upsert(Bookmark bookmark) => _inner.upsert(bookmark);

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) => _inner.waitForPendingWrites(timeout: timeout);

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) =>
      _inner.watchBookmarks(limit: limit);
}
