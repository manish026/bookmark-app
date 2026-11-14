import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  test('seams throw a clear UnimplementedError until overridden', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final reads = <String, void Function()>{
      'repository': () => container.read(bookmarkRepositoryProvider),
      'fetcher': () => container.read(metadataFetcherProvider),
      'queue': () => container.read(pendingQueueProvider),
      'signOut': () => container.read(signOutSafelyProvider),
      'uid': () => container.read(currentUidProvider),
    };
    reads.forEach((name, read) {
      expect(
        read,
        throwsA(predicate((Object e) => e.toString().contains('overridden'))),
        reason: name,
      );
    });
  });

  test('bookmarksProvider streams from the repository', () async {
    final h = Harness();
    await h.repo.upsert(makeBookmark('a'));
    final container = ProviderContainer(
      overrides: [bookmarkRepositoryProvider.overrideWithValue(h.repo)],
    );
    addTearDown(container.dispose);
    final sub = container.listen(bookmarksProvider, (_, _) {});
    await container.read(bookmarksProvider.future);
    expect(sub.read().requireValue.map((b) => b.id), ['a']);
    await h.repo.upsert(makeBookmark('b'));
    await Future<void>.delayed(Duration.zero);
    expect(sub.read().requireValue, hasLength(2));
  });

  test('derived use cases are built from the seams', () {
    final h = Harness();
    final container = ProviderContainer(
      overrides: [
        bookmarkRepositoryProvider.overrideWithValue(h.repo),
        metadataFetcherProvider.overrideWithValue(h.fetcher),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(saveBookmarkProvider), isNotNull);
    expect(container.read(deleteBookmarkProvider), isNotNull);
    expect(container.read(restoreBookmarkProvider), isNotNull);
    expect(container.read(enrichPendingProvider), isNotNull);
  });
}
