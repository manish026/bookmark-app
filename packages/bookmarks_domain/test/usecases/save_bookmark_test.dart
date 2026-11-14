import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

void main() {
  late InMemoryBookmarkRepository repo;
  late FakeMetadataFetcher meta;
  late DateTime clock;
  late SaveBookmark save;

  setUp(() {
    clock = t0;
    repo = InMemoryBookmarkRepository(now: () => clock);
    meta = FakeMetadataFetcher();
    save = SaveBookmark(repository: repo, metadata: meta, now: () => clock);
  });

  test('saves normalised bookmark as complete when metadata is rich', () async {
    meta.script(
      'https://www.youtube.com/watch?v=abc',
      const Ok(
        Metadata(
          title: 'Video',
          imageUrl: 'https://i/x.jpg',
          siteName: 'YouTube',
        ),
      ),
    );
    final r = await save(
      'https://www.youtube.com/watch?v=abc&utm_source=x&si=1#t',
      SavedFrom.share,
    );
    final b = r.valueOrNull!;
    expect(b.normalizedUrl, 'https://www.youtube.com/watch?v=abc');
    expect(b.url, 'https://www.youtube.com/watch?v=abc&utm_source=x&si=1#t');
    expect(b.id, bookmarkIdFor(b.normalizedUrl));
    expect(b.source, BookmarkSource.youtube);
    expect(b.savedFrom, SavedFrom.share);
    expect(b.title, 'Video');
    expect(b.imageUrl, 'https://i/x.jpg');
    expect(b.metadataStatus, MetadataStatus.complete);
    expect(b.metadataAttempts, 1);
    expect(b.createdAt, t0);
    expect(repo.snapshot.single, b);
    expect(meta.calls.single, Uri.parse('https://www.youtube.com/watch?v=abc'));
  });

  test('invalid url fails with InvalidUrl and stores nothing', () async {
    final r = await save('javascript:alert(1)', SavedFrom.add);
    expect(r.failureOrNull, isA<InvalidUrl>());
    expect(repo.snapshot, isEmpty);
    expect(meta.calls, isEmpty);
  });

  test('metadata failure still saves: partial with host title', () async {
    final r = await save('https://example.com/post', SavedFrom.add);
    final b = r.valueOrNull!;
    expect(b.metadataStatus, MetadataStatus.partial);
    expect(b.title, 'example.com');
    expect(b.metadataAttempts, 1);
    expect(repo.snapshot.single.metadataStatus, MetadataStatus.partial);
  });

  test('empty metadata is treated like a failure', () async {
    meta.script('https://example.com/post', const Ok(Metadata()));
    final b = (await save(
      'https://example.com/post',
      SavedFrom.add,
    )).valueOrNull!;
    expect(b.metadataStatus, MetadataStatus.partial);
    expect(b.title, 'example.com');
  });

  test('title only is partial, keeps the real title', () async {
    meta.script('https://example.com/post', const Ok(Metadata(title: 'Hello')));
    final b = (await save(
      'https://example.com/post',
      SavedFrom.add,
    )).valueOrNull!;
    expect(b.metadataStatus, MetadataStatus.partial);
    expect(b.title, 'Hello');
  });

  test('missing title with other fields falls back to host, partial', () async {
    meta.script(
      'https://example.com/post',
      const Ok(Metadata(imageUrl: 'https://i/x')),
    );
    final b = (await save(
      'https://example.com/post',
      SavedFrom.add,
    )).valueOrNull!;
    expect(b.title, 'example.com');
    expect(b.imageUrl, 'https://i/x');
    expect(b.metadataStatus, MetadataStatus.partial);
  });

  test(
    'upsert failure (offline) is returned and metadata not fetched',
    () async {
      repo.upsertFailure = const Offline();
      final r = await save('https://example.com/', SavedFrom.add);
      expect(r.failureOrNull, const Offline());
      expect(meta.calls, isEmpty);
    },
  );

  test('applyMetadata failure still returns Ok(stored)', () async {
    repo.applyMetadataFailure = const Offline();
    meta.script(
      'https://example.com/',
      const Ok(Metadata(title: 'T', siteName: 'S')),
    );
    final r = await save('https://example.com/', SavedFrom.add);
    expect(r.isOk, isTrue);
    expect(r.valueOrNull!.metadataStatus, MetadataStatus.pending);
    expect(r.valueOrNull!.title, isNull);
  });

  test('saving a duplicate keeps createdAt and does not refetch', () async {
    meta.script(
      'https://example.com/a',
      const Ok(Metadata(title: 'T', siteName: 'S')),
    );
    await save('https://example.com/a', SavedFrom.add);
    clock = t0.add(const Duration(days: 1));
    final again = (await save(
      'https://example.com/a?utm_source=x',
      SavedFrom.share,
    )).valueOrNull!;
    expect(repo.snapshot, hasLength(1));
    expect(again.createdAt, t0);
    expect(again.metadataStatus, MetadataStatus.complete);
    expect(meta.calls, hasLength(1));
  });

  test('trims the raw url', () async {
    final b = (await save(
      '  https://example.com/a \n',
      SavedFrom.add,
    )).valueOrNull!;
    expect(b.url, 'https://example.com/a');
  });

  group('fetchMetadata: false', () {
    late SaveBookmark noFetch;
    setUp(() {
      noFetch = SaveBookmark(
        repository: repo,
        metadata: meta,
        now: () => clock,
        fetchMetadata: false,
      );
    });

    test('stores a pending bookmark without calling the fetcher', () async {
      final r = await noFetch('https://example.com/post', SavedFrom.add);
      final b = r.valueOrNull!;
      expect(b.metadataStatus, MetadataStatus.pending);
      expect(b.metadataAttempts, 0);
      expect(b.title, isNull);
      expect(meta.calls, isEmpty);
      expect(repo.snapshot.single, b);
    });

    test('still rejects invalid urls', () async {
      final r = await noFetch('javascript:alert(1)', SavedFrom.add);
      expect(r.failureOrNull, isA<InvalidUrl>());
      expect(repo.snapshot, isEmpty);
    });
  });
}
