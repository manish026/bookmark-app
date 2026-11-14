import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/tag_normalizer.dart';

/// Which slice of the bookmarks a screen shows.
enum BookmarkView {
  /// Everything not archived.
  library,

  /// Status unread (never archived).
  unread,

  /// Favourites that are not archived.
  favorites,

  /// Archived only.
  archive,
}

/// Order by `createdAt`.
enum SortOrder {
  /// Newest first; equal times by id ascending.
  newestFirst,

  /// The exact reverse of [newestFirst].
  oldestFirst,
}

/// A view, optional source and tag, a text query and a sort order, applied
/// in memory to a list of bookmarks. Pure and deterministic.
final class BookmarkFilter {
  /// Creates a filter. The defaults show the whole library, newest first.
  const BookmarkFilter({
    this.view = BookmarkView.library,
    this.source,
    this.tag,
    this.query = '',
    this.sort = SortOrder.newestFirst,
  });

  /// The slice.
  final BookmarkView view;

  /// Only this source, when set.
  final BookmarkSource? source;

  /// Only bookmarks with this tag (compared after [TagNormalizer.normalize]
  /// on both sides), when set and not blank. A tag that cannot be
  /// normalised (too long) matches nothing.
  final String? tag;

  /// Whitespace-separated terms; every term must appear, ignoring case, in
  /// the title, description, site name, url or a tag. Blank: no filter.
  final String query;

  /// Result order.
  final SortOrder sort;

  /// The matching bookmarks of [all], sorted. [all] is not modified.
  List<Bookmark> apply(Iterable<Bookmark> all) {
    final rawTag = tag;
    final filterByTag = rawTag != null && rawTag.trim().isNotEmpty;
    final wanted = filterByTag ? TagNormalizer.normalize(rawTag) : null;
    if (filterByTag && wanted == null) return [];
    final terms = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();

    final out = all.where((b) {
      if (!_inView(b)) return false;
      if (source != null && b.source != source) return false;
      if (wanted != null &&
          !b.tags.any((t) => TagNormalizer.normalize(t) == wanted)) {
        return false;
      }
      if (terms.isEmpty) return true;
      final fields = [
        b.title,
        b.description,
        b.siteName,
        b.url,
        ...b.tags,
      ].whereType<String>().map((s) => s.toLowerCase()).toList();
      return terms.every((t) => fields.any((f) => f.contains(t)));
    }).toList();

    final direction = sort == SortOrder.newestFirst ? 1 : -1;
    return out..sort((a, b) {
      final byDate = b.createdAt.compareTo(a.createdAt);
      return direction * (byDate != 0 ? byDate : a.id.compareTo(b.id));
    });
  }

  bool _inView(Bookmark b) {
    final archived = b.status == BookmarkStatus.archived;
    return switch (view) {
      BookmarkView.library => !archived,
      BookmarkView.unread => b.status == BookmarkStatus.unread,
      BookmarkView.favorites => b.isFavorite && !archived,
      BookmarkView.archive => archived,
    };
  }
}

/// How many non-archived bookmarks carry [tag].
final class TagCount {
  /// Creates a [TagCount].
  const TagCount(this.tag, this.count);

  /// Normalised tag.
  final String tag;

  /// Number of bookmarks.
  final int count;

  @override
  bool operator ==(Object other) =>
      other is TagCount && other.tag == tag && other.count == count;

  @override
  int get hashCode => Object.hash(tag, count);

  @override
  String toString() => 'TagCount($tag, $count)';
}

/// Normalised tags of the non-archived bookmarks in [all], each counted
/// once per bookmark, by count descending then tag ascending.
List<TagCount> tagCounts(Iterable<Bookmark> all) {
  final counts = <String, int>{};
  for (final b in all) {
    if (b.status == BookmarkStatus.archived) continue;
    final tags = {for (final t in b.tags) ?TagNormalizer.normalize(t)};
    for (final t in tags) {
      counts[t] = (counts[t] ?? 0) + 1;
    }
  }
  return [for (final e in counts.entries) TagCount(e.key, e.value)]
    ..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : a.tag.compareTo(b.tag);
    });
}

/// Bookmarks in [all] whose status is unread (archived ones never count).
int unreadCount(Iterable<Bookmark> all) =>
    all.where((b) => b.status == BookmarkStatus.unread).length;

/// Every source that occurs in [all].
Set<BookmarkSource> sourcesPresent(Iterable<Bookmark> all) => {
  for (final b in all) b.source,
};
