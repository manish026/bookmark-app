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
  /// [InvalidUrl], at once or after the write was queued) or that exceed
  /// [UrlNormalizer.maxLength] and so were never sent. They stay in the
  /// guest store; callers remember them so they are not sent again.
  final List<String> skippedIds;
}

/// Uploads every guest bookmark to the account, then clears the uploaded
/// ones from the guest store.
///
/// A bookmark the account does not have yet is created with every field of
/// the guest copy (favourite, tags and status included). One the account
/// already has is left as it is (only `updatedAt` is bumped): the guest
/// copy's favourite, tags and status are not merged into it.
///
/// Bookmarks go up in batches of [batchSize]. After each batch the remote
/// writes are confirmed and only then are that batch's local copies
/// deleted, so a run that stops part-way leaves only unconfirmed items in
/// the guest store (never ones the account already has, which the next
/// account to sign in would otherwise receive too).
///
/// A single item the backend permanently rejects ([PermissionDenied] or
/// [InvalidUrl], for example a URL over the rules' length cap) is skipped:
/// it stays local and the others still migrate. A refusal that arrives
/// after the write was queued is found with
/// [BookmarkRepository.rejectedAmong] for this batch's own ids, so it is
/// caught even if another caller's flush already consumed the one-time
/// report. Any other failure (offline, unauthenticated, unknown) aborts the
/// run and keeps every unconfirmed item local.
class MigrateGuestBookmarks {
  /// Creates the use case.
  MigrateGuestBookmarks({
    required BookmarkRepository local,
    required BookmarkRepository remote,
    this.batchSize = 20,
  }) : _local = local,
       _remote = remote;

  final BookmarkRepository _local;
  final BookmarkRepository _remote;

  /// Bookmarks uploaded per confirmation.
  final int batchSize;

  /// Returns the number of bookmarks migrated (skipped items excluded; use
  /// [callDetailed] to see them).
  Future<Result<int>> call() async =>
      (await callDetailed()).map((r) => r.migrated);

  /// Like [call], also reporting the ids that were skipped. Ids in
  /// [exclude] (known refusals) are neither sent nor deleted.
  Future<Result<GuestMigrationResult>> callDetailed({
    Set<String> exclude = const {},
  }) async {
    final all = <Bookmark>[];
    Object? cursor;
    do {
      final page = await _local.fetchPage(cursor: cursor);
      final value = page.valueOrNull;
      if (value == null) return Result.err(page.failureOrNull!);
      all.addAll(value.items.where((b) => !exclude.contains(b.id)));
      cursor = value.nextCursor;
    } while (cursor != null);

    var migrated = 0;
    final skipped = <String>[];
    // An empty store still confirms once, so a caller learns about a
    // remote that cannot flush.
    var start = 0;
    do {
      final end = (start + batchSize).clamp(0, all.length);
      final batch = all.sublist(start, end);
      start = end;
      final uploaded = <Bookmark>[];
      for (final bookmark in batch) {
        // The rules would refuse it, possibly only after the local write,
        // which would then fail the whole flush: skip it up front instead.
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
      switch (flushed.failureOrNull) {
        // A refusal means the server answered; which ids it hit is checked
        // below.
        case null || PermissionDenied() || InvalidUrl():
          break;
        case final failure:
          return Result.err(failure);
      }
      final refused = await _remote.rejectedAmong(uploaded.map((b) => b.id));
      final refusedIds = refused.valueOrNull;
      if (refusedIds == null) return Result.err(refused.failureOrNull!);

      for (final bookmark in uploaded) {
        if (refusedIds.contains(bookmark.id)) {
          skipped.add(bookmark.id);
          continue;
        }
        final r = await _local.delete(bookmark.id);
        if (!r.isOk) return Result.err(r.failureOrNull!);
        migrated++;
      }
    } while (start < all.length);
    return Result.ok(
      GuestMigrationResult(migrated: migrated, skippedIds: skipped),
    );
  }
}
