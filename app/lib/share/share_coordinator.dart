import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';

/// Something the user should be told about after a share or a flush.
sealed class ShareEvent {
  const ShareEvent();
}

/// A share was saved straight into the active store (guest or account).
final class ShareSaved extends ShareEvent {
  /// Creates a [ShareSaved].
  const ShareSaved(this.bookmark);

  /// The stored bookmark.
  final Bookmark bookmark;
}

/// A share was queued because no session is attached yet (auth state still
/// being restored at cold start).
final class ShareQueued extends ShareEvent {
  /// Creates a [ShareQueued].
  const ShareQueued();
}

/// A save failed; the link stays queued for that session.
final class ShareDeferred extends ShareEvent {
  /// Creates a [ShareDeferred].
  const ShareDeferred(this.failure);

  /// Why the save did not go through.
  final Failure failure;
}

/// The share was rejected (for example [InvalidUrl]).
final class ShareFailed extends ShareEvent {
  /// Creates a [ShareFailed].
  const ShareFailed(this.failure);

  /// Why it was rejected.
  final Failure failure;
}

/// Queued shares were saved when a session started or on resume.
final class PendingFlushed extends ShareEvent {
  /// Creates a [PendingFlushed].
  const PendingFlushed(this.count);

  /// Number of links saved.
  final int count;
}

/// Routes shared URLs (design 6.4, 6.10): saves them through the attached
/// session, otherwise queues them untagged until the first session attaches.
///
/// A session is the guest store ([guestUid]) or a signed-in account (its
/// uid). Each scope attaches its [SaveBookmark] on mount and detaches it on
/// dispose, so this class never builds a repository itself. Flushes are
/// serialised so session starts and resumes never save an entry twice.
class ShareCoordinator {
  /// Creates a coordinator over [queue]. [onEvent] receives user-facing
  /// outcomes.
  ShareCoordinator({
    required PendingQueue queue,
    required void Function(ShareEvent event) onEvent,
    DateTime Function() now = DateTime.now,
  }) : _queue = queue,
       _onEvent = onEvent,
       _queueShare = QueueShare(queue: queue, now: now);

  final PendingQueue _queue;
  final void Function(ShareEvent event) _onEvent;
  final QueueShare _queueShare;

  String? _uid;
  SaveBookmark? _save;
  Future<void> _flushTail = Future.value();

  /// Handles one shared URL.
  Future<void> onShare(String url) async {
    final uid = _uid;
    final save = _save;
    if (uid == null || save == null) {
      final queued = await _queueShare(url, SavedFrom.share);
      switch (queued) {
        case Ok<void>():
          _onEvent(const ShareQueued());
        case Err<void>(:final failure):
          _onEvent(ShareFailed(failure));
      }
      return;
    }
    final saved = await save(url, SavedFrom.share);
    switch (saved) {
      case Ok<Bookmark>(:final value):
        _onEvent(ShareSaved(value));
      case Err<Bookmark>(failure: final InvalidUrl failure):
        _onEvent(ShareFailed(failure));
      case Err<Bookmark>(:final failure):
        // Only promise a retry when the link really is queued.
        final Result<void> queued;
        try {
          queued = await _queueShare(url, SavedFrom.share, uid: uid);
        } on Object catch (error) {
          _onEvent(ShareFailed(Unknown('$error')));
          return;
        }
        switch (queued) {
          case Ok<void>():
            _onEvent(ShareDeferred(failure));
          case Err<void>(failure: final queueFailure):
            _onEvent(ShareFailed(queueFailure));
        }
    }
  }

  /// Binds the session [uid] ([guestUid] for guest mode) and flushes what
  /// it may save.
  Future<void> attachSession(String uid, SaveBookmark save) {
    _uid = uid;
    _save = save;
    return flushPending();
  }

  /// Unbinds the session of [uid]; ignored if another session is attached.
  void detachSession(String uid) {
    if (_uid != uid) return;
    _uid = null;
    _save = null;
  }

  /// Drains the native inbox and saves queued shares for the attached
  /// session. No-op while no session is attached.
  Future<void> flushPending() => _serialised(_flushOnce);

  /// After sign-in (and the guest migration): saves queue entries left
  /// tagged to the guest into the account [uid], then removes them. Ignored
  /// unless [uid] is the attached signed-in session.
  Future<void> adoptGuestEntries(String uid) =>
      _serialised(() => _adoptOnce(uid));

  Future<void> _serialised(Future<void> Function() task) {
    final next = _flushTail.then((_) => task());
    // A failed flush must not block later ones.
    _flushTail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _adoptOnce(String uid) async {
    final save = _save;
    if (uid == guestUid || _uid != uid || save == null) return;
    var saved = 0;
    // Guest-tagged and untagged entries; never another account's.
    for (final entry in await _queue.entriesFor(guestUid)) {
      final result = await save(entry.url, entry.savedFrom);
      if (result.isOk) {
        saved++;
        await _queue.remove(entry);
      } else if (result.failureOrNull is InvalidUrl) {
        await _queue.remove(entry);
      }
    }
    if (saved > 0) _onEvent(PendingFlushed(saved));
  }

  Future<void> _flushOnce() async {
    final uid = _uid;
    final save = _save;
    if (uid == null || save == null) return;
    final flushed = await FlushPendingShares(queue: _queue, save: save)(uid);
    final count = flushed.valueOrNull ?? 0;
    if (count > 0) _onEvent(PendingFlushed(count));
  }

  /// Unbinds any session.
  void dispose() {
    _uid = null;
    _save = null;
  }
}
