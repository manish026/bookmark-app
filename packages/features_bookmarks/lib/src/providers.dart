import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Never _unimplemented(String name) => throw UnimplementedError(
  '$name must be overridden by the app (ProviderScope.overrides).',
);

/// Seam: the app overrides this with its data-layer repository.
final bookmarkRepositoryProvider = Provider<BookmarkRepository>(
  (ref) => _unimplemented('bookmarkRepositoryProvider'),
);

/// Seam: the app overrides this with its metadata fetcher.
final metadataFetcherProvider = Provider<MetadataFetcher>(
  (ref) => _unimplemented('metadataFetcherProvider'),
);

/// Seam: writes summaries; null (the default) turns them off.
final linkSummarizerProvider = Provider<LinkSummarizer?>((ref) => null);

/// Seam: the app overrides this with its pending queue.
final pendingQueueProvider = Provider<PendingQueue>(
  (ref) => _unimplemented('pendingQueueProvider'),
);

/// Seam: the app overrides this with a configured [SignOutSafely].
final signOutSafelyProvider = Provider<SignOutSafely>(
  (ref) => _unimplemented('signOutSafelyProvider'),
);

/// Seam: the app overrides this with the signed-in user's uid.
final currentUidProvider = Provider<String>(
  (ref) => _unimplemented('currentUidProvider'),
);

/// Seam: the app overrides this with whether a user is signed in.
final isSignedInProvider = Provider<bool>(
  (ref) => _unimplemented('isSignedInProvider'),
);

/// Seam: the app wires this to the sign-in sheet.
final requestSignInProvider = Provider<Future<void> Function(BuildContext)>(
  (ref) => _unimplemented('requestSignInProvider'),
);

/// Seam: the app overrides this with the local prompt-state store.
final promptStateStoreProvider = Provider<PromptStateStore>(
  (ref) => _unimplemented('promptStateStoreProvider'),
);

/// When the soft sign-in prompt is allowed to appear.
final signInPromptPolicyProvider = Provider<SignInPromptPolicy>(
  (ref) => SignInPromptPolicy(),
);

/// Whether metadata enrichment runs (false on web); the sign-in prompt
/// then does not wait for a card to finish enriching.
final enrichmentEnabledProvider = Provider<bool>((ref) => true);

// Every provider below that reads a seam declares it in `dependencies`.
// That makes Riverpod build it in the nearest scope overriding a seam (the
// app's per-uid scope) instead of the root, so apps override only the seams.

final saveBookmarkProvider = Provider<SaveBookmark>(
  (ref) => SaveBookmark(
    repository: ref.watch(bookmarkRepositoryProvider),
    metadata: ref.watch(metadataFetcherProvider),
  ),
  dependencies: [bookmarkRepositoryProvider, metadataFetcherProvider],
);

final deleteBookmarkProvider = Provider<DeleteBookmark>(
  (ref) => DeleteBookmark(ref.watch(bookmarkRepositoryProvider)),
  dependencies: [bookmarkRepositoryProvider],
);

final restoreBookmarkProvider = Provider<RestoreBookmark>(
  (ref) => RestoreBookmark(ref.watch(bookmarkRepositoryProvider)),
  dependencies: [bookmarkRepositoryProvider],
);

final enrichPendingProvider = Provider<EnrichPendingBookmarks>(
  (ref) => EnrichPendingBookmarks(
    repository: ref.watch(bookmarkRepositoryProvider),
    metadata: ref.watch(metadataFetcherProvider),
  ),
  dependencies: [bookmarkRepositoryProvider, metadataFetcherProvider],
);

/// Null when summaries are off.
final summarizeBookmarksProvider = Provider<SummarizeBookmarks?>((ref) {
  final summarizer = ref.watch(linkSummarizerProvider);
  return summarizer == null
      ? null
      : SummarizeBookmarks(
          repository: ref.watch(bookmarkRepositoryProvider),
          summarizer: summarizer,
        );
}, dependencies: [bookmarkRepositoryProvider, linkSummarizerProvider]);

/// Number of bookmarks requested from the stream; grows by [pageSize].
const pageSize = 50;

class BookmarkLimit extends Notifier<int> {
  @override
  int build() => pageSize;

  void loadMore() => state += pageSize;
}

final bookmarkLimitProvider = NotifierProvider<BookmarkLimit, int>(
  BookmarkLimit.new,
  dependencies: [bookmarkRepositoryProvider],
);

final bookmarksProvider = StreamProvider<List<Bookmark>>(
  (ref) => ref
      .watch(bookmarkRepositoryProvider)
      .watchBookmarks(limit: ref.watch(bookmarkLimitProvider)),
  retry: (_, _) => null,
  dependencies: [bookmarkRepositoryProvider, bookmarkLimitProvider],
);
