import 'package:bookmarks_domain/src/pending_queue.dart';
import 'package:bookmarks_domain/src/usecases/save_bookmark.dart';
import 'package:core/core.dart';

/// Saves queued shares after sign-in.
class FlushPendingShares {
  /// Creates the use case.
  FlushPendingShares({required PendingQueue queue, required SaveBookmark save})
    : _queue = queue,
      _save = save;

  final PendingQueue _queue;
  final SaveBookmark _save;

  /// Drains the native inbox, then saves every entry [uid] may flush
  /// (its own and untagged ones; never another account's). Saved and invalid
  /// entries are removed; other failures stay queued. Returns the saved count.
  Future<Result<int>> call(String uid) async {
    await _queue.drainNativeInbox(uid: uid);
    var saved = 0;
    for (final entry in await _queue.entriesFor(uid)) {
      final result = await _save(entry.url, entry.savedFrom);
      if (result.isOk) {
        saved++;
        await _queue.remove(entry);
      } else if (result.failureOrNull is InvalidUrl) {
        await _queue.remove(entry);
      }
    }
    return Result.ok(saved);
  }
}
