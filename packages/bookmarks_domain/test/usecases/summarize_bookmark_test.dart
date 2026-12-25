import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

import '../support.dart';

const _summary = LinkSummary(en: 'Short.', hi: 'छोटा।', tags: ['#AI', 'ai']);

void main() {
  late InMemoryBookmarkRepository repo;
  late FakeLinkSummarizer summarizer;
  late SummarizeBookmark summarize;

  setUp(() async {
    repo = InMemoryBookmarkRepository(now: () => t0);
    summarizer = FakeLinkSummarizer()..fallback = const Result.ok(_summary);
    summarize = SummarizeBookmark(repository: repo, summarizer: summarizer);
    await repo.upsert(bookmark('https://a.com/'));
  });

  test('stores both summaries and normalised tags', () async {
    final result = await summarize(repo.snapshot.single);
    expect(result.valueOrNull?.en, 'Short.');
    final b = repo.snapshot.single;
    expect((b.summary, b.summaryHi), ('Short.', 'छोटा।'));
    expect(b.tags, ['ai']);
  });

  test('a stored summary is returned without asking the service', () async {
    await summarize(repo.snapshot.single);
    final again = await summarize(repo.snapshot.single);
    expect(again.valueOrNull?.hi, 'छोटा।');
    expect(summarizer.calls, hasLength(1));
  });

  test('two requests at once ask the service once', () async {
    final b = repo.snapshot.single;
    await Future.wait([summarize(b), summarize(b)]);
    expect(summarizer.calls, hasLength(1));
  });

  test('never replaces tags the user has', () async {
    await repo.setTags(repo.snapshot.single.id, ['mine']);
    await summarize(repo.snapshot.single);
    expect(repo.snapshot.single.tags, ['mine']);
  });

  test('a failure stores nothing and can be tried again', () async {
    summarizer.fallback = const Result.err(Offline());
    final failed = await summarize(repo.snapshot.single);
    expect(failed.failureOrNull, isA<Offline>());
    expect(repo.snapshot.single.summary, isNull);
    summarizer.fallback = const Result.ok(_summary);
    expect((await summarize(repo.snapshot.single)).isOk, isTrue);
  });

  test('a summary that cannot be stored is still returned', () async {
    repo.setFailure = const Unknown();
    expect((await summarize(repo.snapshot.single)).isOk, isTrue);
  });
}
