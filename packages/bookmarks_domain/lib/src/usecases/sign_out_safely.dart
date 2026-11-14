import 'dart:math';

import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/pending_queue.dart';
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

  /// Queued saves tagged to the user, or 1 when only a write flush failed.
  final int unsyncedCount;
}

/// Signs out without silently dropping unsynced saves.
class SignOutSafely {
  /// Creates the use case. [repository] is null when the Firestore-backed
  /// repository is unavailable (nothing to flush).
  SignOutSafely({
    required AuthRepository auth,
    required PendingQueue queue,
    BookmarkRepository? repository,
  }) : _auth = auth,
       _queue = queue,
       _repository = repository;

  final AuthRepository _auth;
  final PendingQueue _queue;
  final BookmarkRepository? _repository;

  /// Flushes pending writes, drains the native inbox, and signs out unless
  /// saves remain unsynced and [force] is false.
  Future<Result<SignOutOutcome>> call({
    required String uid,
    bool force = false,
  }) async {
    final flush = await _repository?.waitForPendingWrites();
    final writesFailed = flush != null && !flush.isOk;
    await _queue.drainNativeInbox(uid: uid);
    final queued = await _queue.countFor(uid);

    if ((writesFailed || queued > 0) && !force) {
      return Result.ok(
        NeedsConfirmation(writesFailed ? max(queued, 1) : queued),
      );
    }
    final signedOut = await _auth.signOut();
    if (!signedOut.isOk) return Result.err(signedOut.failureOrNull!);
    return const Result.ok(SignedOutCleanly());
  }
}
