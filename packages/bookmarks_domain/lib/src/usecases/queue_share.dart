import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/pending_queue.dart';
import 'package:core/core.dart';

/// Stores a shared URL locally when it cannot be saved yet (signed out).
class QueueShare {
  /// Creates the use case.
  QueueShare({
    required PendingQueue queue,
    DateTime Function() now = DateTime.now,
  }) : _queue = queue,
       _now = now;

  final PendingQueue _queue;
  final DateTime Function() _now;

  /// Validates [rawUrl] then enqueues it, tagged with [uid] when known.
  Future<Result<void>> call(
    String rawUrl,
    SavedFrom from, {
    String? uid,
  }) async {
    final normalized = UrlNormalizer.normalize(rawUrl);
    if (!normalized.isOk) return Result.err(normalized.failureOrNull!);
    await _queue.enqueue(
      PendingShare(
        url: rawUrl.trim(),
        savedFrom: from,
        queuedAt: _now(),
        uid: uid,
      ),
    );
    return const Result.ok(null);
  }
}
