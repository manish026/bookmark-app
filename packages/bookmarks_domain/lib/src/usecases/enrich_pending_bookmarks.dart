import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/metadata.dart';
import 'package:bookmarks_domain/src/usecases/metadata_patch.dart';
import 'package:core/core.dart';

/// Retries metadata for bookmarks still `pending` (web-added, interrupted).
class EnrichPendingBookmarks {
  /// Creates the use case.
  EnrichPendingBookmarks({
    required BookmarkRepository repository,
    required MetadataFetcher metadata,
  }) : _repository = repository,
       _metadata = metadata;

  /// Attempts after which a bookmark is marked `failed`.
  static const maxAttempts = 3;

  final BookmarkRepository _repository;
  final MetadataFetcher _metadata;

  /// Returns how many bookmarks received metadata in this run.
  Future<Result<int>> call() async {
    final found = await _repository.findNeedingMetadata(
      maxAttempts: maxAttempts,
    );
    final pending = found.valueOrNull;
    if (pending == null) return Result.err(found.failureOrNull!);

    var enriched = 0;
    for (final bookmark in pending) {
      final uri = Uri.parse(bookmark.normalizedUrl);
      final fetched = await _metadata.fetch(uri);
      final attempts = bookmark.metadataAttempts + 1;
      final usable = fetched.valueOrNull?.isEmpty == false;
      final patch = usable
          ? patchFromFetch(fetched, host: uri.host, attempts: attempts)
          : attempts >= maxAttempts
          ? MetadataPatch(
              status: MetadataStatus.failed,
              attempts: attempts,
              title: uri.host,
            )
          : MetadataPatch(status: MetadataStatus.pending, attempts: attempts);
      final applied = await _repository.applyMetadata(
        id: bookmark.id,
        patch: patch,
      );
      if (usable && applied.isOk) enriched++;
    }
    return Result.ok(enriched);
  }
}
