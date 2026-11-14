import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

void main() {
  test('enqueues a valid url tagged with uid and time', () async {
    final q = InMemoryPendingQueue();
    final r = await QueueShare(queue: q, now: () => t0)(
      'https://example.com/a',
      SavedFrom.share,
      uid: 'u1',
    );
    expect(r.isOk, isTrue);
    expect(q.entries.single, share('https://example.com/a', uid: 'u1'));
  });

  test('untagged when no uid', () async {
    final q = InMemoryPendingQueue();
    await QueueShare(queue: q, now: () => t0)(
      'https://example.com/',
      SavedFrom.add,
    );
    expect(q.entries.single.uid, isNull);
    expect(q.entries.single.savedFrom, SavedFrom.add);
  });

  test('invalid url is rejected and not queued', () async {
    final q = InMemoryPendingQueue();
    final r = await QueueShare(queue: q)('ftp://x.com', SavedFrom.share);
    expect(r.failureOrNull, isA<InvalidUrl>());
    expect(q.entries, isEmpty);
  });
}
