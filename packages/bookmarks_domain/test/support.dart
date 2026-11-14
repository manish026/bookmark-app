import 'package:bookmarks_domain/bookmarks_domain.dart';

final t0 = DateTime.utc(2026, 11, 14, 12);

Bookmark bookmark(
  String url, {
  DateTime? createdAt,
  MetadataStatus status = MetadataStatus.pending,
  int attempts = 0,
  String? title,
}) {
  final at = createdAt ?? t0;
  return Bookmark(
    id: bookmarkIdFor(url),
    url: url,
    normalizedUrl: url,
    source: BookmarkSource.web,
    metadataStatus: status,
    metadataAttempts: attempts,
    status: BookmarkStatus.unread,
    createdAt: at,
    updatedAt: at,
    savedFrom: SavedFrom.add,
    title: title,
  );
}

PendingShare share(String url, {String? uid, DateTime? at}) => PendingShare(
  url: url,
  savedFrom: SavedFrom.share,
  queuedAt: at ?? t0,
  uid: uid,
);
