/// Where a link came from, derived from its host.
enum BookmarkSource {
  /// youtube.com, youtu.be
  youtube,

  /// reddit.com, redd.it
  reddit,

  /// instagram.com
  instagram,

  /// *.substack.com
  substack,

  /// x.com, twitter.com
  x,

  /// Any other site.
  web,
}

/// How far metadata enrichment got.
enum MetadataStatus {
  /// Not fetched yet.
  pending,

  /// Title and at least one more field found.
  complete,

  /// Only a title or host fallback.
  partial,

  /// Gave up after retries.
  failed,
}

/// Reading state.
enum BookmarkStatus {
  /// Default for every new save, and the state a restore from the archive
  /// returns to.
  unread,

  /// Opened or marked read.
  read,

  /// Moved out of the library into the archive.
  archived,
}

/// How the bookmark was created.
enum SavedFrom {
  /// System share sheet.
  share,

  /// In-app Add button.
  add,
}

/// A saved link. Immutable value object.
final class Bookmark {
  /// Creates a [Bookmark]. [tags] is copied into an unmodifiable list.
  Bookmark({
    required this.id,
    required this.url,
    required this.normalizedUrl,
    required this.source,
    required this.metadataStatus,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.savedFrom,
    this.title,
    this.description,
    this.imageUrl,
    this.siteName,
    this.summary,
    this.summaryHi,
    this.summaryAttempts = 0,
    this.metadataAttempts = 0,
    this.isFavorite = false,
    List<String> tags = const [],
    this.schemaVersion = currentSchemaVersion,
  }) : tags = List.unmodifiable(tags);

  /// Current Firestore schema version.
  static const currentSchemaVersion = 1;

  /// SHA-256 hex of [normalizedUrl]; also the Firestore document id.
  final String id;

  /// The URL exactly as shared.
  final String url;

  /// Tracking-stripped canonical form. See `UrlNormalizer`.
  final String normalizedUrl;

  /// Derived from host.
  final BookmarkSource source;

  /// Page title.
  final String? title;

  /// Page description.
  final String? description;

  /// Hotlinked preview image.
  final String? imageUrl;

  /// Site name (og:site_name or host).
  final String? siteName;

  /// Machine-written English summary.
  final String? summary;

  /// The same summary in Hindi.
  final String? summaryHi;

  /// Number of summary attempts so far (caps retries).
  final int summaryAttempts;

  /// Enrichment progress.
  final MetadataStatus metadataStatus;

  /// Number of enrichment attempts so far (caps retries).
  final int metadataAttempts;

  /// Reading state.
  final BookmarkStatus status;

  /// First save time.
  final DateTime createdAt;

  /// Last change time.
  final DateTime updatedAt;

  /// Entry point.
  final SavedFrom savedFrom;

  /// Marked as a favourite.
  final bool isFavorite;

  /// User tags, unmodifiable, in the order stored. Normalised by
  /// `TagNormalizer` when set through `SetTags`.
  final List<String> tags;

  /// Firestore schema version.
  final int schemaVersion;

  /// Copy with changes. Nullable fields can be replaced but not cleared.
  Bookmark copyWith({
    String? title,
    String? description,
    String? imageUrl,
    String? siteName,
    String? summary,
    String? summaryHi,
    int? summaryAttempts,
    MetadataStatus? metadataStatus,
    int? metadataAttempts,
    BookmarkStatus? status,
    DateTime? updatedAt,
    bool? isFavorite,
    List<String>? tags,
  }) => Bookmark(
    id: id,
    url: url,
    normalizedUrl: normalizedUrl,
    source: source,
    title: title ?? this.title,
    description: description ?? this.description,
    imageUrl: imageUrl ?? this.imageUrl,
    siteName: siteName ?? this.siteName,
    summary: summary ?? this.summary,
    summaryHi: summaryHi ?? this.summaryHi,
    summaryAttempts: summaryAttempts ?? this.summaryAttempts,
    metadataStatus: metadataStatus ?? this.metadataStatus,
    metadataAttempts: metadataAttempts ?? this.metadataAttempts,
    status: status ?? this.status,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    savedFrom: savedFrom,
    isFavorite: isFavorite ?? this.isFavorite,
    tags: tags ?? this.tags,
    schemaVersion: schemaVersion,
  );

  @override
  bool operator ==(Object other) =>
      other is Bookmark &&
      other.id == id &&
      other.url == url &&
      other.normalizedUrl == normalizedUrl &&
      other.source == source &&
      other.title == title &&
      other.description == description &&
      other.imageUrl == imageUrl &&
      other.siteName == siteName &&
      other.summary == summary &&
      other.summaryHi == summaryHi &&
      other.summaryAttempts == summaryAttempts &&
      other.metadataStatus == metadataStatus &&
      other.metadataAttempts == metadataAttempts &&
      other.status == status &&
      other.createdAt == createdAt &&
      other.updatedAt == updatedAt &&
      other.savedFrom == savedFrom &&
      other.isFavorite == isFavorite &&
      _sameTags(other.tags, tags) &&
      other.schemaVersion == schemaVersion;

  static bool _sameTags(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    id,
    url,
    normalizedUrl,
    source,
    title,
    description,
    imageUrl,
    siteName,
    summary,
    summaryHi,
    summaryAttempts,
    metadataStatus,
    metadataAttempts,
    status,
    createdAt,
    updatedAt,
    savedFrom,
    isFavorite,
    Object.hashAll(tags),
    schemaVersion,
  );
}

/// One page of bookmarks plus the cursor for the next.
final class BookmarkPage {
  /// Creates a [BookmarkPage].
  const BookmarkPage({required this.items, this.nextCursor});

  /// Items, newest first.
  final List<Bookmark> items;

  /// Opaque cursor; null when there are no more pages.
  final Object? nextCursor;
}
