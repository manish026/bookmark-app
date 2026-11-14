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

final saveBookmarkProvider = Provider<SaveBookmark>(
  (ref) => SaveBookmark(
    repository: ref.watch(bookmarkRepositoryProvider),
    metadata: ref.watch(metadataFetcherProvider),
  ),
);

final deleteBookmarkProvider = Provider<DeleteBookmark>(
  (ref) => DeleteBookmark(ref.watch(bookmarkRepositoryProvider)),
);

final restoreBookmarkProvider = Provider<RestoreBookmark>(
  (ref) => RestoreBookmark(ref.watch(bookmarkRepositoryProvider)),
);

final enrichPendingProvider = Provider<EnrichPendingBookmarks>(
  (ref) => EnrichPendingBookmarks(
    repository: ref.watch(bookmarkRepositoryProvider),
    metadata: ref.watch(metadataFetcherProvider),
  ),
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
);

final bookmarksProvider = StreamProvider<List<Bookmark>>(
  (ref) => ref
      .watch(bookmarkRepositoryProvider)
      .watchBookmarks(limit: ref.watch(bookmarkLimitProvider)),
  retry: (_, _) => null,
);
