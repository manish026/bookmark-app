import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:flutter/foundation.dart';

/// Moves the guest store into an account when a signed-in session starts
/// (design 6.10). One instance lives for the whole app.
///
/// Runs are serialised, so two session starts never upload at the same time;
/// a later run waits for the earlier one and then finds only what is left.
/// The upload only counts as confirmed while [uid] is still the signed-in
/// user (and the session still wants it), so signing out or switching
/// accounts mid-upload keeps the unconfirmed guest links for the next
/// session start instead of deleting them. Links are uploaded in batches and
/// each batch is removed from the guest store as soon as it is confirmed, so
/// an interrupted run never leaves behind links the account already has.
///
/// Guest links the backend permanently refused (rules, invalid or over-long
/// URL) are remembered on the device in [SkippedGuestLinksStore] and never
/// sent again; they stay in the guest list until the user removes them, and
/// are forgotten once the guest store no longer holds them. Other guest
/// links left behind (upload failed or the session ended first) stay the
/// guest's own: after a sign-out they show in the guest list (the app says
/// why), and they upload into whichever account signs in next. Nothing is
/// deleted before it is confirmed.
class GuestMigrator {
  /// Creates a migrator for the device's guest store [local].
  GuestMigrator({
    required BookmarkRepository local,
    required AuthRepository auth,
    required SkippedGuestLinksStore skipped,
    void Function(int count)? onMigrated,
  }) : _local = local,
       _auth = auth,
       _skipped = skipped,
       _onMigrated = onMigrated;

  final BookmarkRepository _local;
  final AuthRepository _auth;
  final SkippedGuestLinksStore _skipped;
  final void Function(int count)? _onMigrated;
  Future<void> _tail = Future.value();

  /// Uploads the guest store into [remote], the repository of [uid].
  /// [isCurrent] says whether the session that asked still wants the run
  /// (false once it was torn down).
  ///
  /// Null when there was nothing to do (no guest links left to send, or
  /// [uid] is no longer signed in); otherwise the number migrated or the
  /// failure.
  Future<Result<int>?> migrate(
    String uid,
    BookmarkRepository remote, {
    bool Function()? isCurrent,
  }) {
    final run = _tail.then((_) => _migrateOnce(uid, remote, isCurrent));
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// Whether the guest store still holds links worth sending (none
  /// uploaded yet, or some whose upload failed). Refused links do not count.
  Future<bool> hasGuestBookmarks() async =>
      (await guestLinkCounts()).waiting > 0;

  /// Guest links still to be uploaded ([waiting]) and those the backend
  /// refused and that stay on this device ([refused]).
  Future<({int waiting, int refused})> guestLinkCounts() async {
    final ids = await _guestIds();
    if (ids == null) return (waiting: 0, refused: 0);
    final refused = (await _skipped.load()).intersection(ids);
    return (waiting: ids.length - refused.length, refused: refused.length);
  }

  /// Every id in the guest store; null if it cannot be read.
  Future<Set<String>?> _guestIds() async {
    final ids = <String>{};
    Object? cursor;
    do {
      final page = (await _local.fetchPage(cursor: cursor)).valueOrNull;
      if (page == null) return null;
      ids.addAll(page.items.map((b) => b.id));
      cursor = page.nextCursor;
    } while (cursor != null);
    return ids;
  }

  bool _isActive(String uid) => switch (_auth.currentState) {
    SignedIn(:final user) => user.uid == uid,
    _ => false,
  };

  Future<Result<int>?> _migrateOnce(
    String uid,
    BookmarkRepository remote,
    bool Function()? isCurrent,
  ) async {
    bool active() => _isActive(uid) && (isCurrent?.call() ?? true);
    if (!active()) return null;
    final ids = await _guestIds();
    if (ids == null || ids.isEmpty) return null;
    final known = await _skipped.load();
    // Forget refusals of links the guest store no longer holds.
    final remembered = known.intersection(ids);
    if (remembered.length != known.length) await _skipped.save(remembered);
    if (ids.difference(remembered).isEmpty) return null;

    final result = await MigrateGuestBookmarks(
      local: _local,
      remote: _WhileSignedIn(remote, active),
    ).callDetailed(exclude: remembered);
    switch (result) {
      case Ok(:final value):
        if (value.skippedIds.isNotEmpty) {
          await _skipped.save({...remembered, ...value.skippedIds});
        }
        if (value.migrated > 0) _onMigrated?.call(value.migrated);
      case Err(:final failure):
        debugPrint('Guest migration failed, will retry: $failure');
    }
    return result.map((r) => r.migrated);
  }
}

/// [BookmarkRepository] that refuses writes and confirmation once its
/// session has ended, so nothing is reported as uploaded for a session that
/// is gone.
class _WhileSignedIn implements BookmarkRepository {
  _WhileSignedIn(this._inner, this._active);

  final BookmarkRepository _inner;
  final bool Function() _active;

  static const _ended = Result<Never>.err(
    Unauthenticated('Session ended during migration'),
  );

  @override
  Future<Result<Bookmark>> upsert(Bookmark bookmark) async =>
      _active() ? _inner.upsert(bookmark) : _ended;

  @override
  Future<Result<void>> waitForPendingWrites({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (!_active()) return _ended;
    final flushed = await _inner.waitForPendingWrites(timeout: timeout);
    if (!_active()) return _ended;
    return flushed;
  }

  @override
  Future<Result<Set<String>>> rejectedAmong(Iterable<String> ids) async =>
      _active() ? _inner.rejectedAmong(ids) : _ended;

  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) => _inner.applyMetadata(id: id, patch: patch);

  @override
  Future<Result<void>> applySummary({
    required String id,
    required SummaryPatch patch,
  }) => _inner.applySummary(id: id, patch: patch);

  @override
  Future<Result<void>> setFavorite(String id, bool value) =>
      _inner.setFavorite(id, value);

  @override
  Future<Result<void>> setStatus(String id, BookmarkStatus status) =>
      _inner.setStatus(id, status);

  @override
  Future<Result<void>> setTags(String id, List<String> tags) =>
      _inner.setTags(id, tags);

  @override
  Future<Result<void>> delete(String id) => _inner.delete(id);

  @override
  Future<Result<BookmarkPage>> fetchPage({Object? cursor, int limit = 50}) =>
      _inner.fetchPage(cursor: cursor, limit: limit);

  @override
  Future<Result<List<Bookmark>>> findNeedingMetadata({
    int maxAttempts = 3,
    int limit = 10,
  }) => _inner.findNeedingMetadata(maxAttempts: maxAttempts, limit: limit);

  @override
  Future<Result<void>> restore(Bookmark bookmark) => _inner.restore(bookmark);

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) =>
      _inner.watchBookmarks(limit: limit);
}
