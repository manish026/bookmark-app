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

  group('signed out', () {
    test('queues the share untagged and raises the sign-in banner', () async {
      await coordinator.onShare('https://example.com/a');

      expect(queue.entries.single.url, 'https://example.com/a');
      expect(queue.entries.single.uid, isNull);
      expect(queue.entries.single.savedFrom, SavedFrom.share);
      expect(coordinator.awaitingSignIn.value, isTrue);
      expect(events.single, isA<ShareQueued>());
    });

    test('rejects an invalid URL without queueing', () async {
      await coordinator.onShare('not a link');

      expect(queue.entries, isEmpty);
      expect(coordinator.awaitingSignIn.value, isFalse);
      expect((events.single as ShareFailed).failure, isA<InvalidUrl>());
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
  });

  group('flush', () {
    test('attaching a session flushes queued shares once and reports the '
        'count', () async {
      await coordinator.onShare('https://example.com/a');
      events.clear();

      await coordinator.attachSession('u1', save());

      expect(repo.snapshot.map((b) => b.url), ['https://example.com/a']);
      expect(queue.entries, isEmpty);
      expect(coordinator.awaitingSignIn.value, isFalse);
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

    test('flushPending is a no-op while signed out', () async {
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
