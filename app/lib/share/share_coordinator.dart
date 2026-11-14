import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:flutter/foundation.dart';

/// Something the user should be told about after a share or a flush.
sealed class ShareEvent {
  const ShareEvent();
}

/// A share was saved straight into the signed-in account.
final class ShareSaved extends ShareEvent {
  /// Creates a [ShareSaved].
  const ShareSaved(this.bookmark);

  /// The stored bookmark.
  final Bookmark bookmark;
}

/// A share was queued because nobody is signed in yet.
final class ShareQueued extends ShareEvent {
  /// Creates a [ShareQueued].
  const ShareQueued();
}

/// A signed-in save failed; the link stays queued for that account.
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

/// Queued shares were saved after sign-in or on resume.
final class PendingFlushed extends ShareEvent {
  /// Creates a [PendingFlushed].
  const PendingFlushed(this.count);

  /// Number of links saved.
  final int count;
}

/// Routes shared URLs (design 6.4): saves them when a session is attached,
/// otherwise queues them locally until sign-in.
///
/// The signed-in scope attaches its session-bound [SaveBookmark] on mount and
/// detaches it on dispose, so this class never builds a repository itself.
/// Flushes are serialised so sign-in and resume never save an entry twice.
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
  final ValueNotifier<bool> _awaitingSignIn = ValueNotifier(false);

  String? _uid;
  SaveBookmark? _save;
  Future<void> _flushTail = Future.value();

  /// True while a share is queued waiting for the user to sign in.
  ValueListenable<bool> get awaitingSignIn => _awaitingSignIn;

  /// Handles one shared URL.
  Future<void> onShare(String url) async {
    final uid = _uid;
    final save = _save;
    if (uid == null || save == null) {
      final queued = await _queueShare(url, SavedFrom.share);
      switch (queued) {
        case Ok<void>():
          _awaitingSignIn.value = true;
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
        await _queueShare(url, SavedFrom.share, uid: uid);
        _onEvent(ShareDeferred(failure));
    }
  }

  /// Binds the signed-in session and flushes what it may save.
  Future<void> attachSession(String uid, SaveBookmark save) {
    _uid = uid;
    _save = save;
    _awaitingSignIn.value = false;
    return flushPending();
  }

  /// Unbinds the session of [uid]; ignored if another session is attached.
  void detachSession(String uid) {
    if (_uid != uid) return;
    _uid = null;
    _save = null;
  }

  /// Drains the native inbox and saves queued shares for the attached
  /// session. No-op while signed out.
  Future<void> flushPending() {
    final next = _flushTail.then((_) => _flushOnce());
    // A failed flush must not block later ones.
    _flushTail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _flushOnce() async {
    final uid = _uid;
    final save = _save;
    if (uid == null || save == null) return;
    final flushed = await FlushPendingShares(queue: _queue, save: save)(uid);
    final count = flushed.valueOrNull ?? 0;
    if (count > 0) _onEvent(PendingFlushed(count));
  }

  /// Releases listeners.
  void dispose() => _awaitingSignIn.dispose();
}
