import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:core/core.dart';

/// Outcome of a completed guest migration run.
final class GuestMigrationResult {
  /// Creates a result.
  const GuestMigrationResult({
    required this.migrated,
    required this.skippedIds,
  });

  /// Bookmarks uploaded, confirmed and removed from the guest store.
  final int migrated;

  /// Ids the backend permanently rejected ([PermissionDenied] or
  /// [InvalidUrl]) or that exceed [UrlNormalizer.maxLength] and so were
  /// never sent. They stay in the guest store and are retried next run.
  final List<String> skippedIds;
}

/// Uploads every guest bookmark to the account, then clears the uploaded
/// ones from the guest store.
///
/// Nothing is deleted locally unless its upsert succeeded and the remote
/// writes were confirmed, so a failed run can simply be retried.
///
/// A single item the backend permanently rejects ([PermissionDenied] or
/// [InvalidUrl], for example a URL over the rules' length cap) is skipped:
/// it stays local and the others still migrate. Any other failure (offline,
/// unauthenticated, unknown) aborts the whole run and keeps everything local.
class MigrateGuestBookmarks {
  /// Creates the use case.
  MigrateGuestBookmarks({
    required BookmarkRepository local,
    required BookmarkRepository remote,
  }) : _local = local,
       _remote = remote;

  final BookmarkRepository _local;
  final BookmarkRepository _remote;

  /// Returns the number of bookmarks migrated (skipped items excluded; use
  /// [callDetailed] to see them).
  Future<Result<int>> call() async =>
      (await callDetailed()).map((r) => r.migrated);

  /// Like [call], also reporting the ids that were skipped.
  Future<Result<GuestMigrationResult>> callDetailed() async {
    final all = <Bookmark>[];
    Object? cursor;
    do {
      final page = await _local.fetchPage(cursor: cursor);
      final value = page.valueOrNull;
      if (value == null) return Result.err(page.failureOrNull!);
      all.addAll(value.items);
      cursor = value.nextCursor;
    } while (cursor != null);

    final uploaded = <Bookmark>[];
    final skipped = <String>[];
    for (final bookmark in all) {
      // The rules would refuse it, possibly only after the local write, which
      // would then fail the whole flush: skip it up front instead.
      if (bookmark.url.length > UrlNormalizer.maxLength ||
          bookmark.normalizedUrl.length > UrlNormalizer.maxLength) {
        skipped.add(bookmark.id);
        continue;
      }
      final r = await _remote.upsert(bookmark);
      switch (r.failureOrNull) {
        case null:
          uploaded.add(bookmark);
        case PermissionDenied() || InvalidUrl():
          skipped.add(bookmark.id);
        case final failure:
          return Result.err(failure);
      }
    }
    final flushed = await _remote.waitForPendingWrites();
    if (!flushed.isOk) return Result.err(flushed.failureOrNull!);

    for (final bookmark in uploaded) {
      final r = await _local.delete(bookmark.id);
      if (!r.isOk) return Result.err(r.failureOrNull!);
    }
    return Result.ok(
      GuestMigrationResult(migrated: uploaded.length, skippedIds: skipped),
    );
  }
}
