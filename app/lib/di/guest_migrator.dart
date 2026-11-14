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
/// user, so signing out (or switching accounts) mid-upload keeps the guest
/// data for the next session start instead of deleting it.
///
/// Guest links left behind (upload failed, refused, or the session ended
/// first) stay the guest's own: after a sign-out they show in the guest list
/// (the app says why), and they upload into whichever account signs in next.
/// Each link is uploaded once; nothing is deleted before it is confirmed.
class GuestMigrator {
  /// Creates a migrator for the device's guest store [local].
  GuestMigrator({
    required BookmarkRepository local,
    required AuthRepository auth,
    void Function(int count)? onMigrated,
  }) : _local = local,
       _auth = auth,
       _onMigrated = onMigrated;

  final BookmarkRepository _local;
  final AuthRepository _auth;
  final void Function(int count)? _onMigrated;
  Future<void> _tail = Future.value();

  /// Uploads the guest store into [remote], the repository of [uid].
  ///
  /// Null when there was nothing to do (empty guest store, or [uid] is no
  /// longer signed in); otherwise the number migrated or the failure.
  Future<Result<int>?> migrate(String uid, BookmarkRepository remote) {
    final run = _tail.then((_) => _migrateOnce(uid, remote));
    _tail = run.then<void>((_) {}, onError: (Object _) {});
    return run;
  }

  /// Whether the guest store still holds links (none uploaded yet, or some
  /// whose upload failed or was refused).
  Future<bool> hasGuestBookmarks() async {
    final probe = await _local.fetchPage(limit: 1);
    return probe.valueOrNull?.items.isNotEmpty ?? false;
  }

  bool _isActive(String uid) => switch (_auth.currentState) {
    SignedIn(:final user) => user.uid == uid,
    _ => false,
  };

  Future<Result<int>?> _migrateOnce(
    String uid,
    BookmarkRepository remote,
  ) async {
    if (!_isActive(uid)) return null;
    final probe = await _local.fetchPage(limit: 1);
    if (probe.valueOrNull?.items.isEmpty ?? false) return null;
    final result = await MigrateGuestBookmarks(
      local: _local,
      remote: _WhileSignedIn(remote, () => _isActive(uid)),
    )();
    switch (result) {
      case Ok<int>(:final value):
        if (value > 0) _onMigrated?.call(value);
      case Err<int>(:final failure):
        debugPrint('Guest migration failed, will retry: $failure');
    }
    return result;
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
    if (!flushed.isOk) return flushed;
    return _active() ? flushed : _ended;
  }

  @override
  Future<Result<void>> applyMetadata({
    required String id,
    required MetadataPatch patch,
  }) => _inner.applyMetadata(id: id, patch: patch);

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
