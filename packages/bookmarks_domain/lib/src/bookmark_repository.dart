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
