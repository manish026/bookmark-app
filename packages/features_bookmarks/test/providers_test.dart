import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter/widgets.dart';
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
      'accountLabel': () => container.read(accountLabelProvider),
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

  testWidgets('a nested scope overriding only the seams re-scopes every '
      'dependent provider', (tester) async {
    final h = Harness();
    await h.repo.upsert(makeBookmark('scoped'));
    late ProviderContainer ref;
    await tester.pumpWidget(
      ProviderScope(
        child: ProviderScope(
          overrides: [
            bookmarkRepositoryProvider.overrideWithValue(h.repo),
            metadataFetcherProvider.overrideWithValue(h.fetcher),
          ],
          child: Builder(
            builder: (context) {
              ref = ProviderScope.containerOf(context);
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    expect(ref.read(saveBookmarkProvider), isNotNull);
    expect(ref.read(deleteBookmarkProvider), isNotNull);
    expect(ref.read(restoreBookmarkProvider), isNotNull);
    expect(ref.read(enrichPendingProvider), isNotNull);
    expect(ref.read(bookmarkLimitProvider), pageSize);
    expect(ref.read(addBookmarkControllerProvider), isA<AddIdle>());
    ref.listen(bookmarksProvider, (_, _) {});
    await tester.pump();
    expect(ref.read(bookmarksProvider).requireValue.map((b) => b.id), [
      'scoped',
    ]);

    await ref
        .read(addBookmarkControllerProvider.notifier)
        .submit('https://example.com/new', SavedFrom.add);
    expect(
      h.repo.snapshot.map((b) => b.url),
      contains('https://example.com/new'),
    );
  });
}
