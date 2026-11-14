import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<ProviderContainer> _container(InMemoryBookmarkRepository repo) async {
  final container = ProviderContainer(
    overrides: [bookmarkRepositoryProvider.overrideWithValue(repo)],
  );
  addTearDown(container.dispose);
  container.listen(visibleBookmarksProvider, (_, _) {});
  await container.read(bookmarksProvider.future);
  return container;
}

List<String> _ids(ProviderContainer c) =>
    c.read(visibleBookmarksProvider).requireValue.map((b) => b.id).toList();

Future<InMemoryBookmarkRepository> _seeded() async {
  final repo = InMemoryBookmarkRepository();
  await repo.upsert(
    makeBookmark(
      'yt',
      title: 'Video about cats',
      source: BookmarkSource.youtube,
      createdAt: epoch,
    ),
  );
  await repo.upsert(
    makeBookmark(
      'rd',
      title: 'Thread',
      source: BookmarkSource.reddit,
      createdAt: epoch.subtract(const Duration(hours: 1)),
    ),
  );
  await repo.upsert(
    makeBookmark(
      'web',
      title: 'Article',
      createdAt: epoch.subtract(const Duration(hours: 2)),
    ),
  );
  await repo.upsert(
    makeBookmark(
      'old',
      title: 'Archived reddit',
      source: BookmarkSource.substack,
      createdAt: epoch.subtract(const Duration(days: 1)),
    ),
  );
  await repo.setStatus('old', BookmarkStatus.archived);
  await repo.setFavorite('rd', true);
  await repo.setTags('web', ['reading', 'dart']);
  await repo.setTags('yt', ['reading']);
  await repo.setStatus('web', BookmarkStatus.read);
  return repo;
}

void main() {
  group('defaults', () {
    test('library, no filters, newest first, search closed', () async {
      final c = await _container(await _seeded());
      expect(c.read(selectedViewProvider), LibrarySection.library);
      expect(c.read(sourceFilterProvider), isNull);
      expect(c.read(tagFilterProvider), isNull);
      expect(c.read(searchQueryProvider), '');
      expect(c.read(searchActiveProvider), isFalse);
      expect(c.read(sortOrderProvider), SortOrder.newestFirst);
      expect(_ids(c), ['yt', 'rd', 'web']);
    });
  });

  group('visibleBookmarksProvider', () {
    test('each section maps to its BookmarkView', () async {
      final c = await _container(await _seeded());
      final views = c.read(selectedViewProvider.notifier);
      views.select(LibrarySection.unread);
      expect(_ids(c), ['yt', 'rd']);
      views.select(LibrarySection.favorites);
      expect(_ids(c), ['rd']);
      views.select(LibrarySection.archive);
      expect(_ids(c), ['old']);
      // The tag browser has no list of its own; the library stays loaded.
      views.select(LibrarySection.tags);
      expect(_ids(c), ['yt', 'rd', 'web']);
    });

    test('source, tag, query and sort combine', () async {
      final c = await _container(await _seeded());
      c.read(sourceFilterProvider.notifier).set(BookmarkSource.reddit);
      expect(_ids(c), ['rd']);
      c.read(sourceFilterProvider.notifier).set(null);

      c.read(tagFilterProvider.notifier).set('reading');
      expect(_ids(c), ['yt', 'web']);
      c.read(sortOrderProvider.notifier).set(SortOrder.oldestFirst);
      expect(_ids(c), ['web', 'yt']);

      c.read(searchQueryProvider.notifier).set('CATS');
      expect(_ids(c), ['yt']);
    });

    test('keeps the loaded cards while Load more refetches', () async {
      final repo = await _seeded();
      final c = await _container(repo);
      c.read(bookmarkLimitProvider.notifier).loadMore();
      final during = c.read(visibleBookmarksProvider);
      expect(during.hasValue, isTrue);
      expect(during.requireValue.map((b) => b.id), ['yt', 'rd', 'web']);
    });

    test('follows the stream', () async {
      final repo = await _seeded();
      final c = await _container(repo);
      await repo.delete('yt');
      await Future<void>.delayed(Duration.zero);
      expect(_ids(c), ['rd', 'web']);
    });
  });

  group('counts', () {
    test(
      'unread count, tag counts and present sources skip the archive',
      () async {
        final c = await _container(await _seeded());
        expect(c.read(unreadCountProvider), 2);
        expect(c.read(tagCountsProvider), const [
          TagCount('reading', 2),
          TagCount('dart', 1),
        ]);
        expect(c.read(sourcesPresentProvider), {
          BookmarkSource.youtube,
          BookmarkSource.reddit,
          BookmarkSource.web,
        });
      },
    );

    test('are empty before the first event', () {
      final c = ProviderContainer(
        overrides: [
          bookmarkRepositoryProvider.overrideWithValue(
            InMemoryBookmarkRepository(),
          ),
        ],
      );
      addTearDown(c.dispose);
      expect(c.read(unreadCountProvider), 0);
      expect(c.read(tagCountsProvider), isEmpty);
      expect(c.read(sourcesPresentProvider), isEmpty);
    });
  });

  group('toggles', () {
    test('selecting the same source again clears it', () async {
      final c = await _container(await _seeded());
      final source = c.read(sourceFilterProvider.notifier);
      source.toggle(BookmarkSource.web);
      expect(c.read(sourceFilterProvider), BookmarkSource.web);
      source.toggle(BookmarkSource.web);
      expect(c.read(sourceFilterProvider), isNull);
    });

    test('sort toggles between the two orders', () async {
      final c = await _container(await _seeded());
      c.read(sortOrderProvider.notifier).toggle();
      expect(c.read(sortOrderProvider), SortOrder.oldestFirst);
      c.read(sortOrderProvider.notifier).toggle();
      expect(c.read(sortOrderProvider), SortOrder.newestFirst);
    });

    test('showTag sets the tag and returns to the library', () async {
      final c = await _container(await _seeded());
      c.read(selectedViewProvider.notifier).select(LibrarySection.tags);
      showTag(c.read, 'dart');
      expect(c.read(selectedViewProvider), LibrarySection.library);
      expect(c.read(tagFilterProvider), 'dart');
      expect(_ids(c), ['web']);
    });

    test('closing search clears the query', () async {
      final c = await _container(await _seeded());
      c.read(searchActiveProvider.notifier).set(true);
      c.read(searchQueryProvider.notifier).set('cats');
      closeSearch(c.read);
      expect(c.read(searchActiveProvider), isFalse);
      expect(c.read(searchQueryProvider), '');
    });

    test('clearFilters resets source, tag and query', () async {
      final c = await _container(await _seeded());
      c.read(sourceFilterProvider.notifier).set(BookmarkSource.web);
      c.read(tagFilterProvider.notifier).set('dart');
      c.read(searchQueryProvider.notifier).set('x');
      expect(c.read(hasActiveFiltersProvider), isTrue);
      clearFilters(c.read);
      expect(c.read(sourceFilterProvider), isNull);
      expect(c.read(tagFilterProvider), isNull);
      expect(c.read(searchQueryProvider), '');
      expect(c.read(hasActiveFiltersProvider), isFalse);
    });
  });

  test('use-case providers are built from the repository', () async {
    final repo = await _seeded();
    final c = await _container(repo);
    await c.read(setFavoriteProvider)('yt', true);
    await c.read(setBookmarkStatusProvider)('yt', BookmarkStatus.archived);
    await c.read(setTagsProvider)('yt', ['#New Tag', 'new tag']);
    final yt = repo.snapshot.firstWhere((b) => b.id == 'yt');
    expect(yt.isFavorite, isTrue);
    expect(yt.status, BookmarkStatus.archived);
    expect(yt.tags, ['new tag']);
  });

  testWidgets('browse state lives in the session scope and starts fresh in '
      'the next one', (tester) async {
    final first = await _seeded();
    final second = InMemoryBookmarkRepository();
    late ProviderContainer scoped;

    Widget scope(InMemoryBookmarkRepository repo, String key) => ProviderScope(
      child: ProviderScope(
        key: ValueKey(key),
        overrides: [bookmarkRepositoryProvider.overrideWithValue(repo)],
        child: Builder(
          builder: (context) {
            scoped = ProviderScope.containerOf(context);
            return const SizedBox();
          },
        ),
      ),
    );

    await tester.pumpWidget(scope(first, 'a'));
    scoped.read(selectedViewProvider.notifier).select(LibrarySection.archive);
    scoped.read(sourceFilterProvider.notifier).set(BookmarkSource.web);
    scoped.read(tagFilterProvider.notifier).set('dart');
    scoped.read(searchActiveProvider.notifier).set(true);
    scoped.read(searchQueryProvider.notifier).set('q');
    scoped.read(sortOrderProvider.notifier).set(SortOrder.oldestFirst);

    await tester.pumpWidget(scope(second, 'b'));
    expect(scoped.read(selectedViewProvider), LibrarySection.library);
    expect(scoped.read(sourceFilterProvider), isNull);
    expect(scoped.read(tagFilterProvider), isNull);
    expect(scoped.read(searchActiveProvider), isFalse);
    expect(scoped.read(searchQueryProvider), '');
    expect(scoped.read(sortOrderProvider), SortOrder.newestFirst);
    scoped.listen(visibleBookmarksProvider, (_, _) {});
    await tester.pump();
    expect(scoped.read(visibleBookmarksProvider).requireValue, isEmpty);
  });
}
