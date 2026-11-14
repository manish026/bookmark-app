import 'package:bookmarks_domain/bookmarks_domain.dart';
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
