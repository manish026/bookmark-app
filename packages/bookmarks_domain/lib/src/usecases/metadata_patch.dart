import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/metadata.dart';
import 'package:core/core.dart';

/// Builds the patch for a fetch outcome. Anything without usable metadata
/// becomes a `partial` bookmark titled with [host].
MetadataPatch patchFromFetch(
  Result<Metadata> fetched, {
  required String host,
  required int attempts,
}) {
  final m = fetched.valueOrNull;
  if (m == null || m.isEmpty) {
    return MetadataPatch(
      status: MetadataStatus.partial,
      attempts: attempts,
      title: host,
    );
  }
  final hasOther =
      m.description != null || m.imageUrl != null || m.siteName != null;
  return MetadataPatch(
    status: m.title != null && hasOther
        ? MetadataStatus.complete
        : MetadataStatus.partial,
    attempts: attempts,
    title: m.title ?? host,
    description: m.description,
    imageUrl: m.imageUrl,
    siteName: m.siteName,
  );
}

/// What the repository will hold after applying [patch]: null fields filled,
/// non-null fields untouched.
Bookmark applyPatchLocally(Bookmark b, MetadataPatch patch, DateTime now) =>
    b.copyWith(
      title: b.title ?? patch.title,
      description: b.description ?? patch.description,
      imageUrl: b.imageUrl ?? patch.imageUrl,
      siteName: b.siteName ?? patch.siteName,
      metadataStatus: patch.status,
      metadataAttempts: patch.attempts,
      updatedAt: now,
    );
