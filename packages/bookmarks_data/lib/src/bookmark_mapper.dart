import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Converts between [Bookmark] and the Firestore document map.
///
/// The document id is [Bookmark.id] and is not part of the map. The map shape
/// is also written by the native share extensions; see FIRESTORE_SCHEMA.md.
abstract final class BookmarkMapper {
  /// Firestore map for [bookmark]. Null optional fields are omitted, as are
  /// `isFavorite` when false and `tags` when empty (writers that do not know
  /// them, such as the share extension, then produce the same documents).
  static Map<String, Object?> toMap(Bookmark bookmark) => {
    'url': bookmark.url,
    'normalizedUrl': bookmark.normalizedUrl,
    'source': bookmark.source.name,
    if (bookmark.title != null) 'title': bookmark.title,
    if (bookmark.description != null) 'description': bookmark.description,
    if (bookmark.imageUrl != null) 'imageUrl': bookmark.imageUrl,
    if (bookmark.siteName != null) 'siteName': bookmark.siteName,
    if (bookmark.summary != null) 'summary': bookmark.summary,
    if (bookmark.summaryHi != null) 'summaryHi': bookmark.summaryHi,
    if (bookmark.summaryAttempts > 0)
      'summaryAttempts': bookmark.summaryAttempts,
    'metadataStatus': bookmark.metadataStatus.name,
    'metadataAttempts': bookmark.metadataAttempts,
    'status': bookmark.status.name,
    if (bookmark.isFavorite) 'isFavorite': true,
    if (bookmark.tags.isNotEmpty) 'tags': bookmark.tags,
    'createdAt': Timestamp.fromDate(bookmark.createdAt),
    'updatedAt': Timestamp.fromDate(bookmark.updatedAt),
    'savedFrom': bookmark.savedFrom.name,
    'schemaVersion': bookmark.schemaVersion,
  };

  /// Parses a document. Never throws: unknown enum values and wrong-typed or
  /// missing fields fall back to safe defaults so data written by a newer
  /// client cannot crash this one. Returns null only when no url is present.
  /// A non-bool `isFavorite` reads as false, a non-list `tags` as empty, and
  /// non-string tag elements are dropped.
  ///
  /// Missing or not-yet-resolved timestamps use [fallbackNow] (default: now).
  static Bookmark? fromMap(
    String id,
    Map<String, Object?> data, {
    DateTime? fallbackNow,
  }) {
    final url = _string(data['url']) ?? _string(data['normalizedUrl']);
    if (url == null) return null;
    final fallback = fallbackNow ?? DateTime.now();
    final createdAt = _time(data['createdAt']) ?? fallback;
    return Bookmark(
      id: id,
      url: url,
      normalizedUrl: _string(data['normalizedUrl']) ?? url,
      source: _enum(BookmarkSource.values, data['source'], BookmarkSource.web),
      title: _string(data['title']),
      description: _string(data['description']),
      imageUrl: _string(data['imageUrl']),
      siteName: _string(data['siteName']),
      summary: _string(data['summary']),
      summaryHi: _string(data['summaryHi']),
      summaryAttempts: _int(data['summaryAttempts']) ?? 0,
      metadataStatus: _enum(
        MetadataStatus.values,
        data['metadataStatus'],
        MetadataStatus.pending,
      ),
      metadataAttempts: _int(data['metadataAttempts']) ?? 0,
      status: _enum(
        BookmarkStatus.values,
        data['status'],
        BookmarkStatus.unread,
      ),
      createdAt: createdAt,
      updatedAt: _time(data['updatedAt']) ?? createdAt,
      savedFrom: _enum(SavedFrom.values, data['savedFrom'], SavedFrom.add),
      isFavorite: data['isFavorite'] == true,
      tags: [
        if (data['tags'] case final List<Object?> tags)
          for (final t in tags)
            if (t is String) t,
      ],
      schemaVersion: _int(data['schemaVersion']) ?? 1,
    );
  }

  static String? _string(Object? v) => v is String ? v : null;

  static int? _int(Object? v) => v is num ? v.toInt() : null;

  static DateTime? _time(Object? v) => switch (v) {
    Timestamp() => v.toDate().toUtc(),
    DateTime() => v.toUtc(),
    _ => null,
  };

  static T _enum<T extends Enum>(List<T> values, Object? raw, T fallback) {
    if (raw is! String) return fallback;
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }
}
