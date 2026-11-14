import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/pending_queue.dart';
import 'package:bookmarks_domain/src/sync_state_stores.dart';
import 'package:core/core.dart';

/// Result of a [SignOutSafely] call.
sealed class SignOutOutcome {
  const SignOutOutcome();
}

/// Signed out; nothing was left unsynced (or the user forced it).
final class SignedOutCleanly extends SignOutOutcome {
  /// Creates a [SignedOutCleanly].
  const SignedOutCleanly();
}

/// Unsynced saves remain; the user must confirm before signing out.
final class NeedsConfirmation extends SignOutOutcome {
  /// Creates a [NeedsConfirmation].
  const NeedsConfirmation(this.unsyncedCount);

  /// Queued saves tagged to the user plus local writes the server has not
  /// received. 0 means some may be unsynced but the number is unknown.
  final int unsyncedCount;
}

/// A store whose writes can exist only on this device until the server
/// receives them (Firestore's local pending writes). Counting and exporting
/// read the local cache only and never wait on the network.
abstract interface class UnsyncedSaves {
  /// Number of changes the server has not received: bookmarks with local
  /// writes plus deletes it has not confirmed.
  Future<Result<int>> countUnsynced();

  /// Issues again every delete this account made that the server has not
  /// confirmed (a cleared cache dropped it). Returns how many.
  Future<Result<int>> replayPendingDeletes();

  /// Copies every bookmark with local writes the server has not received
  /// into [queue], tagged with [uid], so they upload the next time [uid]
  /// signs in even if the local cache is then cleared. Returns how many.
  Future<Result<int>> exportUnsyncedToQueue(
    PendingQueue queue, {
    required String uid,
  });
}

/// Signs out without silently dropping unsynced saves (design 6.3).
///
/// This is the only place that clears the local cache: a sign-out that did
/// not go through here (revoked token, auth error) keeps the cache and its
/// unsent writes, which upload when that account signs in again; the app
/// marks such an account in [UnsyncedAccountsStore]. While another account
/// is marked, the cache is never cleared, because Firestore keeps unsent
/// writes per user and the export below only reaches the signing-out user's
/// own. The cache then holds both accounts' data until the marked account
/// signs in again and its writes reach the server.
class SignOutSafely {
  /// Creates the use case.
  ///
  /// [repository] is null when no account store exists (nothing to flush).
  /// [unsynced] lists writes that only exist on this device; without it an
  /// offline sign-out cannot know what would be lost and keeps the cache.
  /// [flushPending] saves queued shares for a uid while online, so freshly
  /// drained shares do not trigger a needless warning. [clearLocalCache]
  /// drops the device's cached account data after a safe sign-out.
  /// [unsyncedAccounts] holds the accounts whose unsent writes only the
  /// cache has; without it no other account is assumed to have any.
  SignOutSafely({
    required AuthRepository auth,
    required PendingQueue queue,
    BookmarkRepository? repository,
    UnsyncedSaves? unsynced,
    Future<Result<int>> Function(String uid)? flushPending,
    Future<void> Function()? clearLocalCache,
    UnsyncedAccountsStore? unsyncedAccounts,
  }) : _auth = auth,
       _queue = queue,
       _repository = repository,
       _unsynced = unsynced,
       _flushPending = flushPending,
       _clearLocalCache = clearLocalCache,
       _unsyncedAccounts = unsyncedAccounts;

  /// How long a sign-out waits for the server when unsynced changes are
  /// already counted in the cache: they are likely offline, and the count
  /// is known without the server, so the user is not kept waiting.
  static const shortFlushWait = Duration(seconds: 2);

  static const _normalFlushWait = Duration(seconds: 10);

  final AuthRepository _auth;
  final PendingQueue _queue;
  final BookmarkRepository? _repository;
  final UnsyncedSaves? _unsynced;
  final Future<Result<int>> Function(String uid)? _flushPending;
  final Future<void> Function()? _clearLocalCache;
  final UnsyncedAccountsStore? _unsyncedAccounts;

  /// Flushes pending writes and queued shares, then signs out unless saves
  /// remain unsynced and [force] is false. Before signing out, unsent local
  /// writes are copied into the queue tagged with [uid]; the local cache is
  /// cleared only if that copy succeeded and no other account is marked as
  /// having unsent writes in it.
  Future<Result<SignOutOutcome>> call({
    required String uid,
    bool force = false,
  }) async {
    final repository = _repository;
    var flushed = true;
    if (!force) {
      if (repository != null) {
        final wait = await _flushWait();
        flushed = (await repository.waitForPendingWrites(timeout: wait)).isOk;
        await _queue.drainNativeInbox(uid: uid);
        final flushPending = _flushPending;
        if (flushed && flushPending != null) {
          final saved = await flushPending(uid);
          if ((saved.valueOrNull ?? 0) > 0) {
            flushed = (await repository.waitForPendingWrites(timeout: wait))
                .isOk;
          }
        }
      } else {
        await _queue.drainNativeInbox(uid: uid);
      }
      final queued = await _queue.countFor(uid);
      final local = await _countLocal(repository, flushed);
      if (local == null || queued + local > 0) {
        return Result.ok(NeedsConfirmation(queued + (local ?? 0)));
      }
    } else {
      await _queue.drainNativeInbox(uid: uid);
      // Without a list of unsent writes, only a flush proves none remain.
      if (repository != null && _unsynced == null) {
        flushed = (await repository.waitForPendingWrites()).isOk;
      }
    }

    // Firestore keeps pending writes per signed-in user, so they must be
    // copied out before signing out.
    final exported = await _exportLocal(repository, uid, flushed: flushed);
    final others = {...?await _unsyncedAccounts?.load()}..remove(uid);
    final signedOut = await _auth.signOut();
    if (!signedOut.isOk) return Result.err(signedOut.failureOrNull!);
    final accounts = _unsyncedAccounts;
    if (accounts != null) {
      // The cache keeps this account's unsent writes unless they were
      // copied out; mark it so no later sign-out clears them.
      await (exported ? accounts.remove(uid) : accounts.add(uid));
    }
    final clear = _clearLocalCache;
    if (exported && others.isEmpty && clear != null) {
      try {
        await clear();
      } on Object catch (_) {
        // Best effort: sign-out already happened.
      }
    }
    return const Result.ok(SignedOutCleanly());
  }

  /// Short when the cache already shows unsynced changes.
  Future<Duration> _flushWait() async {
    final unsynced = _unsynced;
    if (unsynced == null) return _normalFlushWait;
    final count = (await unsynced.countUnsynced()).valueOrNull ?? 0;
    return count > 0 ? shortFlushWait : _normalFlushWait;
  }

  /// Unsynced local writes; null when they exist but cannot be counted.
  Future<int?> _countLocal(BookmarkRepository? repository, bool flushed) async {
    if (repository == null) return 0;
    final unsynced = _unsynced;
    if (unsynced == null) return flushed ? 0 : null;
    return (await unsynced.countUnsynced()).valueOrNull;
  }

  /// Copies unsent writes into the queue; true if the cache holds none that
  /// exist nowhere else.
  Future<bool> _exportLocal(
    BookmarkRepository? repository,
    String uid, {
    required bool flushed,
  }) async {
    if (repository == null) return true;
    final unsynced = _unsynced;
    if (unsynced == null) return flushed;
    return (await unsynced.exportUnsyncedToQueue(_queue, uid: uid)).isOk;
  }
}
