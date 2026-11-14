import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_id.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/metadata.dart';
import 'package:bookmarks_domain/src/source_detector.dart';
import 'package:bookmarks_domain/src/usecases/metadata_patch.dart';
import 'package:core/core.dart';

/// Single entry point for every save: validates, writes immediately as
/// `pending`, then enriches. Metadata problems never fail the save.
class SaveBookmark {
  /// Creates the use case.
  SaveBookmark({
    required BookmarkRepository repository,
    required MetadataFetcher metadata,
    DateTime Function() now = DateTime.now,
    bool fetchMetadata = true,
  }) : _repository = repository,
       _metadata = metadata,
       _now = now,
       _fetchMetadata = fetchMetadata;

  final BookmarkRepository _repository;
  final MetadataFetcher _metadata;
  final DateTime Function() _now;
  final bool _fetchMetadata;

  /// Saves [rawUrl]. [InvalidUrl] if it is not http(s). Returns the latest
  /// stored bookmark.
  Future<Result<Bookmark>> call(String rawUrl, SavedFrom from) async {
    final normalized = UrlNormalizer.normalize(rawUrl);
    final normalizedUrl = normalized.valueOrNull;
    if (normalizedUrl == null) {
      return Result.err(normalized.failureOrNull!);
    }
    final uri = Uri.parse(normalizedUrl);
    final at = _now();
    final upserted = await _repository.upsert(
      Bookmark(
        id: bookmarkIdFor(normalizedUrl),
        url: rawUrl.trim(),
        normalizedUrl: normalizedUrl,
        source: SourceDetector.fromHost(uri.host),
        metadataStatus: MetadataStatus.pending,
        status: BookmarkStatus.unread,
        createdAt: at,
        updatedAt: at,
        savedFrom: from,
      ),
    );
    final stored = upserted.valueOrNull;
    if (stored == null) return upserted;
    // A duplicate that was already enriched must not be downgraded.
    if (!_fetchMetadata || stored.metadataStatus != MetadataStatus.pending) {
      return Result.ok(stored);
    }

    final fetched = await _metadata.fetch(uri);
    final patch = patchFromFetch(
      fetched,
      host: uri.host,
      attempts: stored.metadataAttempts + 1,
    );
    final applied = await _repository.applyMetadata(
      id: stored.id,
      patch: patch,
    );
    if (!applied.isOk) return Result.ok(stored);
    return Result.ok(applyPatchLocally(stored, patch, _now()));
  }
}
