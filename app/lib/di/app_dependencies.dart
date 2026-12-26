import 'package:bookmark_app/digest/digest_platform.dart';
import 'package:bookmark_app/share/share_intake.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart'
    show Lessons, Topics;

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
    required this.localBookmarkRepository,
    required this.promptStateStore,
    required this.unsyncedAccountsStore,
    required this.skippedGuestLinksStore,
    this.shareIntake,
    this.lessons,
    this.topics,
    this.digest,
    this.digestWriter,
    this.digestTime = (hour: 20, minute: 0),
    this.enrichmentEnabled = true,
    this.fetchMetadata = true,
    this.clearLocalCache = _noop,
  });

  /// Applies the platform rules: on web there is no share intake, no
  /// metadata fetching and no enrichment, and saves (guest or signed in)
  /// stay `pending` so a native client enriches them later (design 6.4,
  /// 6.5).
  ///
  /// [clearLocalCache] runs after sign-out (design 6.3).
  factory AppDependencies.forPlatform({
    required bool isWeb,
    required AuthRepository authRepository,
    required PendingQueue pendingQueue,
    required MetadataFetcher Function() nativeMetadataFetcher,
    required BookmarkRepositoryFactory bookmarkRepositoryFactory,
    required ShareIntake Function() shareIntake,
    Lessons? lessons,
    Topics? topics,
    DigestPlatform? digest,
    DigestWriter? digestWriter,
    ({int hour, int minute}) digestTime = (hour: 20, minute: 0),
    required BookmarkRepository localBookmarkRepository,
    required PromptStateStore promptStateStore,
    required UnsyncedAccountsStore unsyncedAccountsStore,
    required SkippedGuestLinksStore skippedGuestLinksStore,
    Future<void> Function() clearLocalCache = _noop,
  }) {
    if (!isWeb) {
      return AppDependencies(
        authRepository: authRepository,
        pendingQueue: pendingQueue,
        metadataFetcher: nativeMetadataFetcher(),
        bookmarkRepositoryFactory: bookmarkRepositoryFactory,
        localBookmarkRepository: localBookmarkRepository,
        promptStateStore: promptStateStore,
        unsyncedAccountsStore: unsyncedAccountsStore,
        skippedGuestLinksStore: skippedGuestLinksStore,
        shareIntake: shareIntake(),
        lessons: lessons,
        topics: topics,
        digest: digest,
        digestWriter: digestWriter,
        digestTime: digestTime,
        clearLocalCache: clearLocalCache,
      );
    }
    return AppDependencies(
      authRepository: authRepository,
      pendingQueue: pendingQueue,
      metadataFetcher: const _NoFetchMetadataFetcher(),
      bookmarkRepositoryFactory: bookmarkRepositoryFactory,
      localBookmarkRepository: localBookmarkRepository,
      promptStateStore: promptStateStore,
      unsyncedAccountsStore: unsyncedAccountsStore,
      skippedGuestLinksStore: skippedGuestLinksStore,
      enrichmentEnabled: false,
      fetchMetadata: false,
      clearLocalCache: clearLocalCache,
    );
  }

  /// Session source; the only thing that decides who is signed in.
  final AuthRepository authRepository;

  /// Local queue for shares that cannot be saved yet.
  final PendingQueue pendingQueue;

  /// Link-preview fetcher.
  final MetadataFetcher metadataFetcher;

  /// Teaches links; null when no service is configured, and where lessons
  /// are not supported (everything but Android).
  final Lessons? lessons;

  /// Combines links on one subject; null where lessons are.
  final Topics? topics;

  /// Shows the daily topics; null where that is not supported.
  final DigestPlatform? digest;

  /// Groups the day's links by topic; null when no service is configured.
  final DigestWriter? digestWriter;

  /// Local time of the daily topics.
  final ({int hour, int minute}) digestTime;

  /// Called only for a signed-in uid, inside the signed-in scope. Never
  /// called in guest mode.
  final BookmarkRepositoryFactory bookmarkRepositoryFactory;

  /// The device's guest store (design 6.10), one instance for the app's
  /// lifetime. Used by the guest scope and as the migration source.
  final BookmarkRepository localBookmarkRepository;

  /// Persisted counters behind the soft sign-in prompt.
  final PromptStateStore promptStateStore;

  /// Accounts signed out without a confirmed sign-out whose unsent writes
  /// only the local cache holds (design 6.3).
  final UnsyncedAccountsStore unsyncedAccountsStore;

  /// Guest links the backend refused, never sent again (design 6.10).
  final SkippedGuestLinksStore skippedGuestLinksStore;

  /// Platform share sheet source; null where sharing into the app is not
  /// supported (web).
  final ShareIntake? shareIntake;

  /// Whether pending bookmarks are enriched in the background.
  final bool enrichmentEnabled;

  /// Whether a save fetches link metadata itself. False on web, where the
  /// save stays `pending` for a native client to enrich.
  final bool fetchMetadata;

  /// Drops locally cached user data after sign-out (design 6.3). Must not
  /// throw for the app to behave; failures are swallowed by the caller.
  final Future<void> Function() clearLocalCache;
}

Future<void> _noop() async {}

/// Web: link previews cannot be fetched from the browser (CORS), so nothing
/// is requested.
class _NoFetchMetadataFetcher implements MetadataFetcher {
  const _NoFetchMetadataFetcher();

  @override
  Future<Result<Metadata>> fetch(Uri url) async =>
      const Result.err(MetadataUnavailable('Not fetched on web'));
}
