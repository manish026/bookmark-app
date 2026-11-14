import 'package:bookmarks_domain/src/bookmark.dart';

/// A shared URL waiting to be saved (signed out, offline, or from the
/// iOS/macOS share-extension fallback inbox).
final class PendingShare {
  /// Creates a [PendingShare].
  const PendingShare({
    required this.url,
    required this.savedFrom,
    required this.queuedAt,
    this.uid,
  });

  /// URL as shared.
  final String url;

  /// Entry point.
  final SavedFrom savedFrom;

  /// When it was queued.
  final DateTime queuedAt;

  /// Uid active when queued, if known. Entries with a uid are only ever
  /// flushed into that same account.
  final String? uid;

  @override
  bool operator ==(Object other) =>
      other is PendingShare &&
      other.url == url &&
      other.savedFrom == savedFrom &&
      other.queuedAt == queuedAt &&
      other.uid == uid;

  @override
  int get hashCode => Object.hash(url, savedFrom, queuedAt, uid);
}

/// Durable local queue of [PendingShare]s.
abstract interface class PendingQueue {
  /// Appends an entry.
  Future<void> enqueue(PendingShare share);

  /// Entries a given [uid] may flush: those tagged with [uid] and untagged ones.
  Future<List<PendingShare>> entriesFor(String uid);

  /// Number of entries tagged to [uid] (used for the sign-out warning).
  Future<int> countFor(String uid);

  /// Removes one entry after it was saved.
  Future<void> remove(PendingShare share);

  /// Moves entries from the native App Group inbox (iOS/macOS) into the
  /// queue. No-op on other platforms.
  Future<void> drainNativeInbox({String? uid});
}
