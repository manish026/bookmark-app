import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:core/core.dart';

/// Storage boundary for the signed-in user's bookmarks.
///
/// Implementations are bound to one uid and must never be reachable while
/// signed out. Writes are local-first (optimistic).
abstract interface class BookmarkRepository {
  /// Live list, newest first, for the first [limit] items.
  Stream<List<Bookmark>> watchBookmarks({int limit = 50});

  /// Next page after [cursor] (null = first page).
  Future<Result<BookmarkPage>> fetchPage({Object? cursor, int limit = 50});

  /// Creates the bookmark, or if one with the same id exists leaves
  /// `createdAt` and any filled fields untouched and only bumps `updatedAt`.
  /// Returns the stored bookmark.
  Future<Result<Bookmark>> upsert(Bookmark bookmark);

  /// Fills metadata fields that are currently null and sets status and
  /// attempts. Never overwrites a non-null field.
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  });

  /// Fills [Bookmark.summary] and [Bookmark.summaryHi] where null, sets the
  /// attempt count, and sets the tags only if the bookmark has none, so a
  /// user's own tags are never replaced. Same semantics as [setFavorite];
  /// tags over the [setTags] limits are [InvalidInput].
  Future<Result<void>> applySummary({
    required String id,
    required SummaryPatch patch,
  });

  /// Sets [Bookmark.isFavorite]. Like every write here it is local-first
  /// (never waits on the server), bumps `updatedAt` only and keeps
  /// `createdAt` and every other field. [NotFound] if [id] does not exist.
  Future<Result<void>> setFavorite(String id, bool value);

  /// Sets [Bookmark.status] (archive = [BookmarkStatus.archived], restore
  /// from the archive = [BookmarkStatus.unread]). Same semantics as
  /// [setFavorite].
  Future<Result<void>> setStatus(String id, BookmarkStatus status);

  /// Replaces [Bookmark.tags] with [tags] exactly as given (normalising is
  /// the `SetTags` use case's job); an empty list clears them. Same
  /// semantics as [setFavorite]. As a defence, more than
  /// [maxTagsPerBookmark] tags, an empty tag or a tag longer than
  /// [maxTagLength] UTF-16 code units is [InvalidInput], checked before the
  /// id is looked up.
  Future<Result<void>> setTags(String id, List<String> tags);

  /// Deletes by id. Deleting a missing id is a success.
  Future<Result<void>> delete(String id);

  /// Re-creates a deleted bookmark exactly as it was (undo).
  Future<Result<void>> restore(Bookmark bookmark);

  /// Resolves when every local write has reached the server.
  /// [Offline] if it cannot within [timeout].
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  });

  /// The subset of [ids] whose last write was accepted locally but refused
  /// by the server later (after the write had been reported as saved).
  /// Reading does not consume anything: a rejection stays visible to every
  /// caller until a new write for that id is issued. Stores that answer
  /// every write at once return an empty set.
  Future<Result<Set<String>>> rejectedAmong(Iterable<String> ids);

  /// Bookmarks whose metadata is pending and attempts < [maxAttempts].
  Future<Result<List<Bookmark>>> findNeedingMetadata({
    int maxAttempts = 3,
    int limit = 10,
  });
}

/// Most tags one bookmark may carry (also enforced by the security rules).
const maxTagsPerBookmark = 20;

/// Longest tag, in UTF-16 code units.
const maxTagLength = 40;

/// The repositories' defensive check for [BookmarkRepository.setTags]:
/// [InvalidInput] when [tags] has more than [maxTagsPerBookmark] entries or
/// an empty one, one over [maxTagLength] or one with a line break, else null. The security rules
/// enforce the same (counting characters, so never stricter than this).
InvalidInput? checkTagLimits(List<String> tags) {
  if (tags.length > maxTagsPerBookmark) {
    return const InvalidInput('More than $maxTagsPerBookmark tags');
  }
  for (final t in tags) {
    if (t.isEmpty || t.length > maxTagLength || t.contains('\n')) {
      return const InvalidInput(
        'Tag empty, over $maxTagLength characters or with a line break',
      );
    }
  }
  return null;
}

/// Fields written by summarising.
final class SummaryPatch {
  /// Creates a [SummaryPatch].
  const SummaryPatch({
    required this.attempts,
    this.summary,
    this.summaryHi,
    this.tags = const [],
  });

  /// New attempt count.
  final int attempts;

  /// English summary to fill if currently null.
  final String? summary;

  /// Hindi summary to fill if currently null.
  final String? summaryHi;

  /// Normalised tags to set if there are none.
  final List<String> tags;

  /// What [b] becomes, `updatedAt` aside.
  Bookmark applyTo(Bookmark b) => b.copyWith(
    summary: b.summary ?? summary,
    summaryHi: b.summaryHi ?? summaryHi,
    summaryAttempts: attempts,
    tags: b.tags.isEmpty ? tags : b.tags,
  );
}

/// Fields written by enrichment.
final class MetadataPatch {
  /// Creates a [MetadataPatch].
  const MetadataPatch({
    required this.status,
    required this.attempts,
    this.title,
    this.description,
    this.imageUrl,
    this.siteName,
  });

  /// New status.
  final MetadataStatus status;

  /// New attempt count.
  final int attempts;

  /// Title to fill if currently null.
  final String? title;

  /// Description to fill if currently null.
  final String? description;

  /// Image to fill if currently null.
  final String? imageUrl;

  /// Site name to fill if currently null.
  final String? siteName;
}
