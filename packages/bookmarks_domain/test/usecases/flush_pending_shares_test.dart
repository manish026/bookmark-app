import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

void main() {
  late InMemoryBookmarkRepository repo;
  late InMemoryPendingQueue queue;
  late FlushPendingShares flush;

  setUp(() {
    repo = InMemoryBookmarkRepository();
    queue = InMemoryPendingQueue();
    flush = FlushPendingShares(
      queue: queue,
      save: SaveBookmark(
        repository: repo,
        metadata: FakeMetadataFetcher(),
        now: () => t0,
      ),
    );
  });

  test(
    'drains native inbox first and saves tagged + untagged entries',
    () async {
      queue.nativeInbox = [share('https://inbox.com/', uid: 'u1')];
      await queue.enqueue(share('https://a.com/', uid: 'u1'));
      await queue.enqueue(share('https://b.com/'));
      final r = await flush('u1');
      expect(r.valueOrNull, 3);
      expect(queue.drainCalls, 1);
      expect(queue.entries, isEmpty);
      expect(repo.snapshot.map((b) => b.url).toSet(), {
        'https://inbox.com/',
        'https://a.com/',
        'https://b.com/',
      });
    },
  );

  test('never flushes another account\'s entries', () async {
    await queue.enqueue(share('https://mine.com/', uid: 'u1'));
    await queue.enqueue(share('https://theirs.com/', uid: 'u2'));
    final r = await flush('u1');
    expect(r.valueOrNull, 1);
    expect(queue.entries.single.uid, 'u2');
    expect(repo.snapshot.single.url, 'https://mine.com/');
  });

  test('invalid urls are dropped', () async {
    await queue.enqueue(share('not a url', uid: 'u1'));
    await queue.enqueue(share('https://ok.com/', uid: 'u1'));
    final r = await flush('u1');
    expect(r.valueOrNull, 1);
    expect(queue.entries, isEmpty);
  });

  test('save failures leave the entry queued', () async {
    repo.upsertFailure = const Offline();
    await queue.enqueue(share('https://a.com/', uid: 'u1'));
    final r = await flush('u1');
    expect(r.valueOrNull, 0);
    expect(queue.entries, hasLength(1));
  });

  test('empty queue returns zero', () async {
    expect((await flush('u1')).valueOrNull, 0);
  });
}
