import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/sync_state_stores.dart';
import 'package:bookmarks_domain/src/usecases/sign_out_safely.dart';
import 'package:core/core.dart';

/// Run when an account's session starts (and retried while it fails):
/// finishes what an earlier session of that account left only on this
/// device (design 6.3).
///
/// 1. Deletes the server never confirmed are issued again, since a cleared
///    cache dropped them (the bookmark would otherwise come back).
/// 2. If the account is marked in [UnsyncedAccountsStore] (it was signed
///    out without a confirmed sign-out, so Firestore kept its unsent writes
///    in the cache), its writes upload now that it is signed in again; once
///    the server has answered them the mark is removed, and the cache may
///    be cleared by a later confirmed sign-out again.
class SettleSignedInAccount {
  /// Creates the use case for the session's [repository].
  SettleSignedInAccount({
    required BookmarkRepository repository,
    required UnsyncedAccountsStore accounts,
    UnsyncedSaves? unsynced,
  }) : _repository = repository,
       _accounts = accounts,
       _unsynced = unsynced;

  final BookmarkRepository _repository;
  final UnsyncedAccountsStore _accounts;
  final UnsyncedSaves? _unsynced;

  /// Ok when nothing is left to settle for [uid]; otherwise the failure
  /// (for example [Offline]) and the caller retries later.
  Future<Result<void>> call(String uid) async {
    final unsynced = _unsynced;
    if (unsynced != null) {
      final replayed = await unsynced.replayPendingDeletes();
      if (!replayed.isOk) return Result.err(replayed.failureOrNull!);
    }
    if (!(await _accounts.load()).contains(uid)) return const Result.ok(null);
    final flushed = await _repository.waitForPendingWrites();
    switch (flushed.failureOrNull) {
      // A refusal is still the server's answer: nothing is left unsent.
      case null || PermissionDenied() || InvalidUrl():
        await _accounts.remove(uid);
        return const Result.ok(null);
      case final failure:
        return Result.err(failure);
    }
  }
}
