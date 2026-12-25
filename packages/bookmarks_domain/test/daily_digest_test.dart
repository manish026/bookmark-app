import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:test/test.dart';

DigestLink _link(String title, [List<String> tags = const []]) =>
    DigestLink(url: 'https://a.com/$title', title: title, tags: tags);

void main() {
  test('nextDigestAt is today before the time, tomorrow from it on', () {
    expect(nextDigestAt(DateTime(2026, 12, 31, 19, 59)).day, 31);
    expect(nextDigestAt(DateTime(2026, 12, 31, 20)), DateTime(2027, 1, 1, 20));
    expect(
      nextDigestAt(DateTime(2026, 12, 25, 9), hour: 9, minute: 30),
      DateTime(2026, 12, 25, 9, 30),
    );
  });

  test('digestLinks takes the day before, newest first, once each', () {
    final due = DateTime(2026, 12, 25, 20);
    Bookmark at(String url, DateTime t) => Bookmark(
      id: url,
      url: url,
      normalizedUrl: url,
      source: BookmarkSource.web,
      metadataStatus: MetadataStatus.complete,
      status: BookmarkStatus.unread,
      createdAt: t,
      updatedAt: t,
      savedFrom: SavedFrom.share,
    );
    final all = [
      at('https://old.com/', DateTime(2026, 12, 24, 19, 59)),
      at('https://first.com/', DateTime(2026, 12, 24, 20)),
      at('https://last.com/', DateTime(2026, 12, 25, 19, 59)),
      at('https://next.com/', due),
    ];
    List<String> urls(DateTime d) => [
      for (final l in digestLinks(all, d)) l.url,
    ];
    expect(urls(due), ['https://last.com/', 'https://first.com/']);
    expect(urls(DateTime(2026, 12, 26, 20)), ['https://next.com/']);
  });

  test('topicsFromTags puts every link in one topic, largest first', () {
    final topics = topicsFromTags([
      _link('a'),
      _link('b', ['ai', 'x']),
      _link('c', ['ai']),
    ]);
    expect(
      [for (final t in topics) (t.name, t.links.length)],
      [('ai', 2), ('Other', 1)],
    );
  });

  test('a topic survives JSON', () {
    final t = DigestTopic.fromJson(
      DigestTopic(
        name: 'AI',
        en: 'E',
        hi: 'ह',
        links: [
          _link('a', ['ai']),
        ],
      ).toJson(),
    );
    expect((t.name, t.en, t.hi), ('AI', 'E', 'ह'));
    expect((t.links.single.title, t.links.single.tags.single), ('a', 'ai'));
  });
}
