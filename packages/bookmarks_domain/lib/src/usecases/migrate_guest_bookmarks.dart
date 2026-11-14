import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:core/core.dart';

/// Uploads every guest bookmark to the account, then clears the guest store.
///
/// Nothing is deleted locally unless every upsert succeeded and the remote
/// writes were confirmed, so a failed run can simply be retried.
class MigrateGuestBookmarks {
  /// Creates the use case.
  MigrateGuestBookmarks({
    required BookmarkRepository local,
    required BookmarkRepository remote,
  }) : _local = local,
       _remote = remote;

  final BookmarkRepository _local;
  final BookmarkRepository _remote;

  /// Returns the number of bookmarks migrated.
  Future<Result<int>> call() async {
    final all = <Bookmark>[];
    Object? cursor;
    do {
      final page = await _local.fetchPage(cursor: cursor);
      final value = page.valueOrNull;
      if (value == null) return Result.err(page.failureOrNull!);
      all.addAll(value.items);
      cursor = value.nextCursor;
    } while (cursor != null);

    for (final bookmark in all) {
      final r = await _remote.upsert(bookmark);
      if (!r.isOk) return Result.err(r.failureOrNull!);
    }
    final flushed = await _remote.waitForPendingWrites();
    if (!flushed.isOk) return Result.err(flushed.failureOrNull!);

    for (final bookmark in all) {
      final r = await _local.delete(bookmark.id);
      if (!r.isOk) return Result.err(r.failureOrNull!);
    }
    return Result.ok(all.length);
  }
}
