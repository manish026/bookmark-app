import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

const _summary = LinkSummary(en: 'Short.', hi: 'छोटा।', tags: ['#AI', 'ai']);

void main() {
  late InMemoryBookmarkRepository repo;
  late FakeLinkSummarizer summarizer;
  late SummarizeBookmarks summarize;

  setUp(() {
    repo = InMemoryBookmarkRepository(now: () => t0);
    summarizer = FakeLinkSummarizer()..fallback = const Result.ok(_summary);
    summarize = SummarizeBookmarks(repository: repo, summarizer: summarizer);
  });

  Bookmark ready(String url) => bookmark(url, status: MetadataStatus.complete);

  test('stores both summaries and normalised tags', () async {
    await repo.upsert(ready('https://a.com/'));
    expect(await summarize(repo.snapshot), 1);
    final b = repo.snapshot.single;
    expect(b.summary, 'Short.');
    expect(b.summaryHi, 'छोटा।');
    expect(b.summaryAttempts, 1);
    expect(b.tags, ['ai']);
  });

  test('never replaces tags the user has', () async {
    await repo.upsert(ready('https://a.com/').copyWith(tags: ['mine']));
    await summarize(repo.snapshot);
    expect(repo.snapshot.single.tags, ['mine']);
    expect(repo.snapshot.single.summary, 'Short.');
  });

  test('needsSummary: only loaded, unarchived links without one', () {
    final b = ready('https://a.com/');
    expect(SummarizeBookmarks.needsSummary(b), isTrue);
    expect(
      SummarizeBookmarks.needsSummary(
        b.copyWith(metadataStatus: MetadataStatus.pending),
      ),
      isFalse,
    );
    expect(
      SummarizeBookmarks.needsSummary(
        b.copyWith(status: BookmarkStatus.archived),
      ),
      isFalse,
    );
    expect(SummarizeBookmarks.needsSummary(b.copyWith(summary: 'S')), isFalse);
    expect(
      SummarizeBookmarks.needsSummary(b.copyWith(summaryAttempts: 3)),
      isFalse,
    );
  });

  test('offline stops the run and uses no attempt', () async {
    await repo.upsert(ready('https://a.com/'));
    await repo.upsert(ready('https://b.com/'));
    summarizer.fallback = const Result.err(Offline());
    expect(await summarize(repo.snapshot), 0);
    expect(summarizer.calls, hasLength(1));
    expect(repo.snapshot.map((b) => b.summaryAttempts), [0, 0]);
  });

  test('another failure uses one attempt and goes on', () async {
    await repo.upsert(ready('https://a.com/'));
    await repo.upsert(ready('https://b.com/'));
    summarizer.fallback = const Result.err(Unknown());
    await summarize(repo.snapshot);
    expect(repo.snapshot.map((b) => b.summaryAttempts), [1, 1]);
  });

  test('a page without enough text is not tried again', () async {
    await repo.upsert(ready('https://a.com/'));
    summarizer.fallback = const Result.err(InvalidInput());
    await summarize(repo.snapshot);
    expect(SummarizeBookmarks.needsSummary(repo.snapshot.single), isFalse);
  });

  test('handles at most batchSize links per run', () async {
    for (var i = 0; i < 7; i++) {
      await repo.upsert(ready('https://a.com/$i'));
    }
    expect(await summarize(repo.snapshot), SummarizeBookmarks.batchSize);
  });
}
