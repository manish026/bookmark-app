import 'package:bookmark_app/share/share_coordinator.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  late InMemoryPendingQueue queue;
  late InMemoryBookmarkRepository repo;
  late List<ShareEvent> events;
  late ShareCoordinator coordinator;

  SaveBookmark save() =>
      SaveBookmark(repository: repo, metadata: FakeMetadataFetcher());

  setUp(() {
    queue = InMemoryPendingQueue();
    repo = InMemoryBookmarkRepository();
    events = [];
    coordinator = ShareCoordinator(
      queue: queue,
      onEvent: events.add,
      now: () => DateTime.utc(2026, 11, 14),
    );
  });

  tearDown(() => coordinator.dispose());

  group('no session yet (auth still unknown)', () {
    test('queues the share untagged', () async {
      await coordinator.onShare('https://example.com/a');

      expect(queue.entries.single.url, 'https://example.com/a');
      expect(queue.entries.single.uid, isNull);
      expect(queue.entries.single.savedFrom, SavedFrom.share);
      expect(events.single, isA<ShareQueued>());
    });

    test('rejects an invalid URL without queueing', () async {
      await coordinator.onShare('not a link');

      expect(queue.entries, isEmpty);
      expect((events.single as ShareFailed).failure, isA<InvalidUrl>());
    });

    test(
      'the first session to attach (the guest) gets the queued share',
      () async {
        await coordinator.onShare('https://example.com/cold');
        events.clear();

        await coordinator.attachSession(guestUid, save());

        expect(repo.snapshot.single.url, 'https://example.com/cold');
        expect(queue.entries, isEmpty);
        expect((events.single as PendingFlushed).count, 1);
      },
    );
  });

  group('guest session', () {
    test('saves the share straight into the guest store', () async {
      await coordinator.attachSession(guestUid, save());
      events.clear();

      await coordinator.onShare('https://example.com/a');

      expect(repo.snapshot.single.url, 'https://example.com/a');
      expect(repo.snapshot.single.savedFrom, SavedFrom.share);
      expect(queue.entries, isEmpty);
      expect(events.single, isA<ShareSaved>());
    });

    test('a failed guest save stays queued tagged as the guest', () async {
      await coordinator.attachSession(guestUid, save());
      events.clear();
      repo.upsertFailure = const Unknown('disk full');

      await coordinator.onShare('https://example.com/a');

      expect(queue.entries.single.uid, guestUid);
      expect(events.single, isA<ShareDeferred>());
    });

    test('flushing drains the native inbox into the guest store but never '
        "another account's entries", () async {
      await coordinator.attachSession(guestUid, save());
      events.clear();
      queue.nativeInbox = [
        PendingShare(
          url: 'https://example.com/inbox',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
        ),
        PendingShare(
          url: 'https://example.com/theirs',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'u1',
        ),
      ];

      await coordinator.flushPending();

      expect(queue.drainCalls, 2);
      expect(repo.snapshot.single.url, 'https://example.com/inbox');
      expect(queue.entries.single.uid, 'u1');
      expect((events.single as PendingFlushed).count, 1);
    });
  });

  group('guest leftovers after sign-in', () {
    PendingShare entry(String path, String? uid) => PendingShare(
      url: 'https://example.com/$path',
      savedFrom: SavedFrom.share,
      queuedAt: DateTime.utc(2026),
      uid: uid,
    );

    test('moves guest-tagged entries into the new account, never another '
        "account's", () async {
      await queue.enqueue(entry('guest', guestUid));
      await queue.enqueue(entry('theirs', 'someone-else'));
      await coordinator.attachSession('u1', save());
      expect(repo.snapshot, isEmpty, reason: 'attach alone keeps them');
      events.clear();

      await coordinator.adoptGuestEntries('u1');

      expect(repo.snapshot.single.url, 'https://example.com/guest');
      expect(queue.entries.single.uid, 'someone-else');
      expect((events.single as PendingFlushed).count, 1);
    });

    test(
      'is ignored for the guest session itself and for a stale uid',
      () async {
        await queue.enqueue(entry('guest', guestUid));
        await coordinator.attachSession(guestUid, save());
        final flushedByAttach = repo.snapshot.length;
        await repo.delete(repo.snapshot.single.id);
        await queue.enqueue(entry('guest-2', guestUid));

        await coordinator.adoptGuestEntries(guestUid);
        await coordinator.adoptGuestEntries('u1');

        expect(flushedByAttach, 1);
        expect(repo.snapshot, isEmpty);
        expect(queue.entries.single.url, 'https://example.com/guest-2');
      },
    );

    test('a failed save keeps the entry for the next try', () async {
      await queue.enqueue(entry('guest', guestUid));
      await coordinator.attachSession('u1', save());
      repo.upsertFailure = const Offline();

      await coordinator.adoptGuestEntries('u1');

      expect(queue.entries.single.uid, guestUid);
    });
  });

  group('signed in', () {
    test('saves immediately with savedFrom share', () async {
      await coordinator.attachSession('u1', save());
      events.clear();

      await coordinator.onShare('https://example.com/a');

      expect(repo.snapshot.single.url, 'https://example.com/a');
      expect(repo.snapshot.single.savedFrom, SavedFrom.share);
      expect(queue.entries, isEmpty);
      expect(events.single, isA<ShareSaved>());
    });

    test('reports InvalidUrl and saves nothing', () async {
      await coordinator.attachSession('u1', save());
      events.clear();

      await coordinator.onShare('ftp://example.com/a');

      expect(repo.snapshot, isEmpty);
      expect((events.single as ShareFailed).failure, isA<InvalidUrl>());
    });

    test('keeps a failed save in the queue tagged with the uid', () async {
      await coordinator.attachSession('u1', save());
      events.clear();
      repo.upsertFailure = const Unknown('boom');

      await coordinator.onShare('https://example.com/a');

      expect(queue.entries.single.uid, 'u1');
      expect(events.single, isA<ShareDeferred>());
    });

    test('reports ShareFailed, not a retry promise, when queueing also '
        'fails', () async {
      final failing = _FailingQueue();
      coordinator.dispose();
      coordinator = ShareCoordinator(
        queue: failing,
        onEvent: events.add,
        now: () => DateTime.utc(2026, 11, 14),
      );
      await coordinator.attachSession('u1', save());
      events.clear();
      repo.upsertFailure = const Unknown('boom');

      await coordinator.onShare('https://example.com/a');

      expect(events.whereType<ShareDeferred>(), isEmpty);
      final failed = events.single as ShareFailed;
      expect(failed.failure, isA<Unknown>());
      expect(failed.failure.toString(), contains('disk full'));
      expect(failing.entries, isEmpty);
    });
  });

  group('flush', () {
    test('attaching a session flushes queued shares once and reports the '
        'count', () async {
      await coordinator.onShare('https://example.com/a');
      events.clear();

      await coordinator.attachSession('u1', save());

      expect(repo.snapshot.map((b) => b.url), ['https://example.com/a']);
      expect(queue.entries, isEmpty);
      expect((events.single as PendingFlushed).count, 1);
    });

    test('never flushes another account\'s entries', () async {
      await queue.enqueue(
        PendingShare(
          url: 'https://example.com/other',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'someone-else',
        ),
      );

      await coordinator.attachSession('u1', save());

      expect(repo.snapshot, isEmpty);
      expect(queue.entries.single.uid, 'someone-else');
      expect(events, isEmpty);
    });

    test('flushPending drains the native inbox when signed in', () async {
      await coordinator.attachSession('u1', save());
      queue.nativeInbox = [
        PendingShare(
          url: 'https://example.com/inbox',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'u1',
        ),
      ];

      await coordinator.flushPending();

      expect(repo.snapshot.single.url, 'https://example.com/inbox');
      expect((events.last as PendingFlushed).count, 1);
    });

    test('flushPending is a no-op while no session is attached', () async {
      await coordinator.flushPending();

      expect(queue.drainCalls, 0);
    });

    test('concurrent flushes save each entry exactly once', () async {
      await coordinator.onShare('https://example.com/a');
      final counting = CountingRepository(repo);
      final saveCounting = SaveBookmark(
        repository: counting,
        metadata: FakeMetadataFetcher(),
      );

      await Future.wait([
        coordinator.attachSession('u1', saveCounting),
        coordinator.flushPending(),
        coordinator.flushPending(),
      ]);

      expect(counting.upserts, 1);
      expect(queue.entries, isEmpty);
    });

    test('detaching the session returns to queueing', () async {
      await coordinator.attachSession('u1', save());
      coordinator.detachSession('u1');

      await coordinator.onShare('https://example.com/a');

      expect(repo.snapshot, isEmpty);
      expect(queue.entries.single.uid, isNull);
    });

    test('a stale detach for another uid keeps the current session', () async {
      await coordinator.attachSession('u2', save());
      coordinator.detachSession('u1');

      await coordinator.onShare('https://example.com/a');

      expect(repo.snapshot, hasLength(1));
    });
  });
}

/// A queue that cannot persist anything.
class _FailingQueue extends InMemoryPendingQueue {
  @override
  Future<void> enqueue(PendingShare share) async =>
      throw StateError('disk full');
}
