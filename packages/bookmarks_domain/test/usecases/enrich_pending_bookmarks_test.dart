import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

void main() {
  late InMemoryBookmarkRepository repo;
  late FakeMetadataFetcher meta;
  late EnrichPendingBookmarks enrich;

  setUp(() {
    repo = InMemoryBookmarkRepository();
    meta = FakeMetadataFetcher();
    enrich = EnrichPendingBookmarks(repository: repo, metadata: meta);
  });

  test('completes pending bookmarks and returns the count', () async {
    await repo.upsert(bookmark('https://a.com/'));
    meta.script(
      'https://a.com/',
      const Ok(Metadata(title: 'A', imageUrl: 'https://i/a')),
    );
    final r = await enrich();
    expect(r.valueOrNull, 1);
    final b = repo.snapshot.single;
    expect(b.metadataStatus, MetadataStatus.complete);
    expect(b.title, 'A');
    expect(b.metadataAttempts, 1);
  });

  test('title only becomes partial', () async {
    await repo.upsert(bookmark('https://a.com/'));
    meta.script('https://a.com/', const Ok(Metadata(title: 'A')));
    await enrich();
    expect(repo.snapshot.single.metadataStatus, MetadataStatus.partial);
  });

  test('failure increments attempts and stays pending below the cap', () async {
    await repo.upsert(bookmark('https://a.com/', attempts: 1));
    final r = await enrich();
    expect(r.valueOrNull, 0);
    final b = repo.snapshot.single;
    expect(b.metadataStatus, MetadataStatus.pending);
    expect(b.metadataAttempts, 2);
  });

  test('third failed attempt marks failed with host title', () async {
    await repo.upsert(bookmark('https://a.com/x', attempts: 2));
    await enrich();
    final b = repo.snapshot.single;
    expect(b.metadataStatus, MetadataStatus.failed);
    expect(b.metadataAttempts, 3);
    expect(b.title, 'a.com');
  });

  test('retry cap: failed bookmarks are never fetched again', () async {
    await repo.upsert(bookmark('https://a.com/', attempts: 2));
    await enrich();
    meta.calls.clear();
    await enrich();
    expect(meta.calls, isEmpty);
  });

  test('already-complete bookmarks are ignored', () async {
    await repo.upsert(
      bookmark('https://a.com/', status: MetadataStatus.complete),
    );
    await enrich();
    expect(meta.calls, isEmpty);
  });

  test('repository failure is propagated', () async {
    repo.findFailure = const Offline();
    expect((await enrich()).failureOrNull, const Offline());
  });

  test('one failing apply does not stop the others', () async {
    await repo.upsert(bookmark('https://a.com/1', createdAt: t0));
    await repo.upsert(
      bookmark(
        'https://a.com/2',
        createdAt: t0.add(const Duration(minutes: 1)),
      ),
    );
    meta
      ..script('https://a.com/1', const Ok(Metadata(title: '1', siteName: 's')))
      ..script(
        'https://a.com/2',
        const Ok(Metadata(title: '2', siteName: 's')),
      );
    repo.applyMetadataFailure = const Offline();
    await enrich();
    expect(meta.calls, hasLength(2));
  });
}
