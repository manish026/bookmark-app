import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/src/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

/// A destination of the navigation bar or rail.
enum LibrarySection {
  /// Everything not archived ([BookmarkView.library]).
  library,

  /// [BookmarkView.unread].
  unread,

  /// [BookmarkView.favorites].
  favorites,

  /// [BookmarkView.archive].
  archive,

  /// The tag browser. It has no list of its own.
  tags;

  /// The list slice this section shows.
  BookmarkView get view => switch (this) {
    LibrarySection.library || LibrarySection.tags => BookmarkView.library,
    LibrarySection.unread => BookmarkView.unread,
    LibrarySection.favorites => BookmarkView.favorites,
    LibrarySection.archive => BookmarkView.archive,
  };
}

/// Seam: the signed-in account's label (email or display name) for the
/// avatar menu; null for a guest. The app overrides it per session scope.
final accountLabelProvider = Provider<String?>(
  (ref) => throw UnimplementedError(
    'accountLabelProvider must be overridden by the app '
    '(ProviderScope.overrides).',
  ),
);

// Every browse provider depends on the repository seam, so it lives in the
// per-account scope and starts fresh for each account (nothing leaks
// between sessions).
final _scoped = [bookmarkRepositoryProvider];

/// Holds one value; [set] replaces it.
class SettableNotifier<T> extends Notifier<T> {
  /// Starts at [initial].
  SettableNotifier(this.initial);

  /// The value of a fresh scope.
  final T initial;

  @override
  T build() => initial;

  /// Replaces the value.
  void set(T value) => state = value;
}

/// The selected navigation destination.
class SectionNotifier extends Notifier<LibrarySection> {
  @override
  LibrarySection build() => LibrarySection.library;

  /// Shows [section].
  void select(LibrarySection section) => state = section;
}

/// The source filter; selecting the active source again clears it.
class SourceFilterNotifier extends SettableNotifier<BookmarkSource?> {
  /// Starts without a filter.
  SourceFilterNotifier() : super(null);

  /// Selects [source], or clears the filter when it is already selected.
  void toggle(BookmarkSource source) => state = state == source ? null : source;
}

/// The sort order of the list.
class SortOrderNotifier extends SettableNotifier<SortOrder> {
  /// Starts newest first.
  SortOrderNotifier() : super(SortOrder.newestFirst);

  /// Switches between newest and oldest first.
  void toggle() => state = state == SortOrder.newestFirst
      ? SortOrder.oldestFirst
      : SortOrder.newestFirst;
}

final selectedViewProvider = NotifierProvider<SectionNotifier, LibrarySection>(
  SectionNotifier.new,
  dependencies: _scoped,
);

final sourceFilterProvider =
    NotifierProvider<SourceFilterNotifier, BookmarkSource?>(
      SourceFilterNotifier.new,
      dependencies: _scoped,
    );

final tagFilterProvider = NotifierProvider<SettableNotifier<String?>, String?>(
  () => SettableNotifier<String?>(null),
  dependencies: _scoped,
);

final searchQueryProvider = NotifierProvider<SettableNotifier<String>, String>(
  () => SettableNotifier<String>(''),
  dependencies: _scoped,
);

final searchActiveProvider = NotifierProvider<SettableNotifier<bool>, bool>(
  () => SettableNotifier<bool>(false),
  dependencies: _scoped,
);

final sortOrderProvider = NotifierProvider<SortOrderNotifier, SortOrder>(
  SortOrderNotifier.new,
  dependencies: _scoped,
);

/// The filter the list applies, from the browse state.
final bookmarkFilterProvider = Provider<BookmarkFilter>(
  (ref) => BookmarkFilter(
    view: ref.watch(selectedViewProvider).view,
    source: ref.watch(sourceFilterProvider),
    tag: ref.watch(tagFilterProvider),
    query: ref.watch(searchQueryProvider),
    sort: ref.watch(sortOrderProvider),
  ),
  dependencies: [
    selectedViewProvider,
    sourceFilterProvider,
    tagFilterProvider,
    searchQueryProvider,
    sortOrderProvider,
  ],
);

/// Whether a source, tag or search narrows the list.
final hasActiveFiltersProvider = Provider<bool>(
  (ref) =>
      ref.watch(sourceFilterProvider) != null ||
      (ref.watch(tagFilterProvider)?.trim().isNotEmpty ?? false) ||
      ref.watch(searchQueryProvider).trim().isNotEmpty,
  dependencies: [sourceFilterProvider, tagFilterProvider, searchQueryProvider],
);

/// The loaded bookmarks after the filter. Only the loaded window (see
/// [bookmarkLimitProvider]) is filtered and sorted.
final visibleBookmarksProvider = Provider<AsyncValue<List<Bookmark>>>((ref) {
  final filter = ref.watch(bookmarkFilterProvider);
  final all = ref.watch(bookmarksProvider);
  // A loaded value wins over a reload or an error (whenData would drop
  // it), so the cards stay while "Load more" refetches.
  if (all.hasValue) return AsyncData(filter.apply(all.requireValue));
  if (all.hasError) return AsyncError(all.error!, all.stackTrace!);
  return const AsyncLoading();
}, dependencies: [bookmarkFilterProvider, bookmarksProvider]);

/// How many links the current section and filters show (the item badge);
/// 0 while loading.
final visibleCountProvider = Provider<int>(
  (ref) => ref.watch(visibleBookmarksProvider).value?.length ?? 0,
  dependencies: [visibleBookmarksProvider],
);

List<Bookmark> _loaded(Ref ref) => ref.watch(bookmarksProvider).value ?? [];

/// Unread bookmarks among the loaded ones.
final unreadCountProvider = Provider<int>(
  (ref) => unreadCount(_loaded(ref)),
  dependencies: [bookmarksProvider],
);

/// Tags of the loaded, non-archived bookmarks with their counts.
final tagCountsProvider = Provider<List<TagCount>>(
  (ref) => tagCounts(_loaded(ref)),
  dependencies: [bookmarksProvider],
);

/// Sources of the loaded, non-archived bookmarks (the filter chips).
final sourcesPresentProvider = Provider<Set<BookmarkSource>>(
  (ref) => sourcesPresent(
    _loaded(ref).where((b) => b.status != BookmarkStatus.archived),
  ),
  dependencies: [bookmarksProvider],
);

final setFavoriteProvider = Provider<SetFavorite>(
  (ref) => SetFavorite(ref.watch(bookmarkRepositoryProvider)),
  dependencies: _scoped,
);

final setBookmarkStatusProvider = Provider<SetBookmarkStatus>(
  (ref) => SetBookmarkStatus(ref.watch(bookmarkRepositoryProvider)),
  dependencies: _scoped,
);

final setTagsProvider = Provider<SetTags>(
  (ref) => SetTags(ref.watch(bookmarkRepositoryProvider)),
  dependencies: _scoped,
);

/// `ref.read` of a widget or a container.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// Filters the library by [tag] (from the tag browser).
void showTag(ProviderReader read, String tag) {
  read(tagFilterProvider.notifier).set(tag);
  read(selectedViewProvider.notifier).select(LibrarySection.library);
}

/// Leaves search mode and drops the query.
void closeSearch(ProviderReader read) {
  read(searchQueryProvider.notifier).set('');
  read(searchActiveProvider.notifier).set(false);
}

/// Drops the source, tag and search filters.
void clearFilters(ProviderReader read) {
  read(sourceFilterProvider.notifier).set(null);
  read(tagFilterProvider.notifier).set(null);
  read(searchQueryProvider.notifier).set('');
}
