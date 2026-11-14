import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:test/test.dart';

final _t0 = DateTime.utc(2026, 11, 14, 12);

Bookmark _b(
  String slug, {
  int hour = 0,
  BookmarkSource source = BookmarkSource.web,
  BookmarkStatus status = BookmarkStatus.unread,
  bool favorite = false,
  List<String> tags = const [],
  String? title,
  String? description,
  String? siteName,
  String? id,
}) {
  final url = 'https://example.com/$slug';
  final at = _t0.add(Duration(hours: hour));
  return Bookmark(
    id: id ?? bookmarkIdFor(url),
    url: url,
    normalizedUrl: url,
    source: source,
    title: title,
    description: description,
    siteName: siteName,
    metadataStatus: MetadataStatus.complete,
    status: status,
    isFavorite: favorite,
    tags: tags,
    createdAt: at,
    updatedAt: at,
    savedFrom: SavedFrom.add,
  );
}

/// Every combination of status, favourite and source, with varied tags
/// and text, plus createdAt ties.
final _fixture = <Bookmark>[
  _b(
    'flutter-state',
    hour: 1,
    source: BookmarkSource.youtube,
    favorite: true,
    tags: ['flutter', 'state mgmt'],
    title: 'Flutter State Management',
    siteName: 'YouTube',
  ),
  _b(
    'reddit-dart',
    hour: 2,
    source: BookmarkSource.reddit,
    status: BookmarkStatus.read,
    tags: ['dart'],
    title: 'r/dartlang: Isolates',
    description: 'Talk about isolates and Flutter',
  ),
  _b(
    'archived-fav',
    hour: 3,
    source: BookmarkSource.youtube,
    status: BookmarkStatus.archived,
    favorite: true,
    tags: ['flutter', 'old'],
    title: 'Old Flutter talk',
  ),
  _b(
    'archived-plain',
    hour: 4,
    source: BookmarkSource.web,
    status: BookmarkStatus.archived,
    tags: ['old'],
    siteName: 'Example Blog',
  ),
  _b(
    'cafe',
    hour: 5,
    source: BookmarkSource.substack,
    tags: ['café', 'Écoles'],
    title: 'CAFÉ culture',
  ),
  _b('bare', hour: 5, source: BookmarkSource.x),
  _b(
    'insta',
    hour: 6,
    source: BookmarkSource.instagram,
    status: BookmarkStatus.read,
    favorite: true,
    tags: ['photo', 'dart'],
    description: 'A photo essay',
  ),
  _b('tie-a', hour: 7, id: 'a' * 64, tags: ['tie'], title: 'Tie one'),
  _b('tie-b', hour: 7, id: 'b' * 64, tags: ['tie'], title: 'Tie two'),
];

/// Independent, naive oracle for [BookmarkFilter.apply].
List<Bookmark> _oracle(List<Bookmark> all, BookmarkFilter f) {
  final out = all.where((b) {
    final archived = b.status == BookmarkStatus.archived;
    final inView = switch (f.view) {
      BookmarkView.library => !archived,
      BookmarkView.unread => b.status == BookmarkStatus.unread,
      BookmarkView.favorites => b.isFavorite && !archived,
      BookmarkView.archive => archived,
    };
    if (!inView) return false;
    if (f.source != null && b.source != f.source) return false;
    final tag = f.tag;
    if (tag != null && tag.trim().isNotEmpty) {
      final want = TagNormalizer.normalize(tag);
      if (!b.tags.any((t) => TagNormalizer.normalize(t) == want)) return false;
      if (want == null) return false;
    }
    final terms = f.query
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .map((t) => t.toLowerCase());
    final hay = [
      b.title,
      b.description,
      b.siteName,
      b.url,
      ...b.tags,
    ].whereType<String>().map((s) => s.toLowerCase()).toList();
    return terms.every((t) => hay.any((h) => h.contains(t)));
  }).toList();
  out.sort((a, b) {
    final c = b.createdAt.compareTo(a.createdAt);
    return c != 0 ? c : a.id.compareTo(b.id);
  });
  return f.sort == SortOrder.newestFirst ? out : out.reversed.toList();
}

List<String> _slugs(Iterable<Bookmark> l) => [
  for (final b in l) b.url.substring('https://example.com/'.length),
];

void main() {
  group('BookmarkFilter views', () {
    test('defaults: library, no source, no tag, empty query, newest first', () {
      const f = BookmarkFilter();
      expect(f.view, BookmarkView.library);
      expect(f.source, isNull);
      expect(f.tag, isNull);
      expect(f.query, '');
      expect(f.sort, SortOrder.newestFirst);
    });

    test('library excludes archived, newest first, ties by id', () {
      expect(_slugs(const BookmarkFilter().apply(_fixture)), [
        'tie-a',
        'tie-b',
        'insta',
        // 'cafe' and 'bare' tie at hour 5: ordered by id.
        ...(['cafe', 'bare']..sort(
          (a, b) =>
              bookmarkIdFor('https://example.com/$a')
                  .compareTo(bookmarkIdFor('https://example.com/$b')),
        )),
        'reddit-dart',
        'flutter-state',
      ]);
    });

    test('unread is status unread only', () {
      expect(
        _slugs(const BookmarkFilter(view: BookmarkView.unread).apply(_fixture))
            .toSet(),
        {'flutter-state', 'cafe', 'bare', 'tie-a', 'tie-b'},
      );
    });

    test('favorites excludes archived favourites', () {
      expect(
        _slugs(
          const BookmarkFilter(view: BookmarkView.favorites).apply(_fixture),
        ),
        ['insta', 'flutter-state'],
      );
    });

    test('archive is archived only', () {
      expect(
        _slugs(
          const BookmarkFilter(view: BookmarkView.archive).apply(_fixture),
        ),
        ['archived-plain', 'archived-fav'],
      );
    });

    test('oldest first is the exact reverse of newest first', () {
      final newest = const BookmarkFilter().apply(_fixture);
      final oldest = const BookmarkFilter(sort: SortOrder.oldestFirst)
          .apply(_fixture);
      expect(oldest, newest.reversed.toList());
      expect(_slugs(oldest).first, 'flutter-state');
    });
  });

  group('BookmarkFilter source, tag and query', () {
    test('source filter', () {
      expect(
        _slugs(
          const BookmarkFilter(source: BookmarkSource.youtube).apply(_fixture),
        ),
        ['flutter-state'],
      );
      expect(
        _slugs(
          const BookmarkFilter(
            view: BookmarkView.archive,
            source: BookmarkSource.youtube,
          ).apply(_fixture),
        ),
        ['archived-fav'],
      );
    });

    test('tag filter compares normalised tags', () {
      for (final tag in ['dart', 'DART', '#dart', '  Dart ']) {
        expect(_slugs(BookmarkFilter(tag: tag).apply(_fixture)), [
          'insta',
          'reddit-dart',
        ], reason: tag);
      }
      // Stored tags that are not normalised still match.
      expect(_slugs(const BookmarkFilter(tag: 'écoles').apply(_fixture)), [
        'cafe',
      ]);
      expect(_slugs(const BookmarkFilter(tag: 'State  Mgmt').apply(_fixture)), [
        'flutter-state',
      ]);
    });

    test('a blank tag is no filter; an invalid tag matches nothing', () {
      expect(
        const BookmarkFilter(tag: '').apply(_fixture),
        const BookmarkFilter().apply(_fixture),
      );
      expect(
        const BookmarkFilter(tag: '  ').apply(_fixture),
        const BookmarkFilter().apply(_fixture),
      );
      expect(BookmarkFilter(tag: 'x' * 41).apply(_fixture), isEmpty);
    });

    test('every query term must match some field, case-insensitively', () {
      expect(_slugs(const BookmarkFilter(query: 'flutter').apply(_fixture)), [
        'reddit-dart',
        'flutter-state',
      ]);
      expect(
        _slugs(const BookmarkFilter(query: 'FLUTTER isolates').apply(_fixture)),
        ['reddit-dart'],
      );
      // Terms may match different fields (title + tag).
      expect(
        _slugs(const BookmarkFilter(query: 'management mgmt').apply(_fixture)),
        ['flutter-state'],
      );
      expect(_slugs(const BookmarkFilter(query: 'café').apply(_fixture)), [
        'cafe',
      ]);
      expect(_slugs(const BookmarkFilter(query: 'Café').apply(_fixture)), [
        'cafe',
      ]);
      // url
      expect(_slugs(const BookmarkFilter(query: '/insta').apply(_fixture)), [
        'insta',
      ]);
      // siteName, only in the archive
      expect(
        _slugs(
          const BookmarkFilter(
            view: BookmarkView.archive,
            query: 'example blog',
          ).apply(_fixture),
        ),
        ['archived-plain'],
      );
      expect(
        const BookmarkFilter(query: 'flutter nomatch').apply(_fixture),
        isEmpty,
      );
    });

    test('empty and whitespace-only queries do not filter', () {
      final all = const BookmarkFilter().apply(_fixture);
      for (final q in ['', ' ', '\t\n ']) {
        expect(BookmarkFilter(query: q).apply(_fixture), all);
      }
    });

    test('every view x source x tag x query x sort matches the oracle', () {
      final sources = <BookmarkSource?>[null, ...BookmarkSource.values];
      const tags = <String?>[
        null,
        '',
        'dart',
        '#Flutter',
        'old',
        'tie',
        'none',
      ];
      const queries = ['', 'flutter', 'TIE one', 'example', 'é', 'zzz'];
      var combos = 0;
      for (final view in BookmarkView.values) {
        for (final source in sources) {
          for (final tag in tags) {
            for (final query in queries) {
              for (final sort in SortOrder.values) {
                final f = BookmarkFilter(
                  view: view,
                  source: source,
                  tag: tag,
                  query: query,
                  sort: sort,
                );
                final got = f.apply(_fixture);
                expect(
                  got,
                  _oracle(_fixture, f),
                  reason: '$view $source $tag "$query" $sort',
                );
                // Deterministic regardless of input order.
                expect(f.apply(_fixture.reversed), got);
                combos++;
              }
            }
          }
        }
      }
      expect(combos, 4 * 7 * 7 * 6 * 2);
    });

    test('apply does not modify its input', () {
      final input = List.of(_fixture);
      const BookmarkFilter(sort: SortOrder.oldestFirst).apply(input);
      expect(input, _fixture);
    });
  });

  group('aggregates', () {
    test('tagCounts over non-archived, count desc then tag asc', () {
      expect(tagCounts(_fixture), [
        const TagCount('dart', 2),
        const TagCount('tie', 2),
        const TagCount('café', 1),
        const TagCount('flutter', 1),
        const TagCount('photo', 1),
        const TagCount('state mgmt', 1),
        // Plain code-unit order: 'é' sorts after ASCII letters.
        const TagCount('écoles', 1),
      ]);
      expect(tagCounts(const []), isEmpty);
    });

    test('tagCounts counts a tag once per bookmark', () {
      final b = _b('dupe', tags: ['x', 'X', '#x']);
      expect(tagCounts([b]), [const TagCount('x', 1)]);
    });

    test('TagCount equality', () {
      expect(const TagCount('a', 1), const TagCount('a', 1));
      expect(const TagCount('a', 1).hashCode, const TagCount('a', 1).hashCode);
      expect(const TagCount('a', 1), isNot(const TagCount('a', 2)));
      expect(const TagCount('a', 1).tag, 'a');
      expect(const TagCount('a', 1).count, 1);
    });

    test('unreadCount counts unread, never archived', () {
      expect(unreadCount(_fixture), 5);
      expect(unreadCount(const []), 0);
    });

    test('sourcesPresent lists every source in the input', () {
      expect(sourcesPresent(_fixture), {
        BookmarkSource.youtube,
        BookmarkSource.reddit,
        BookmarkSource.web,
        BookmarkSource.substack,
        BookmarkSource.x,
        BookmarkSource.instagram,
      });
      expect(sourcesPresent([_b('only', source: BookmarkSource.reddit)]), {
        BookmarkSource.reddit,
      });
      expect(sourcesPresent(const []), isEmpty);
    });
  });
}
