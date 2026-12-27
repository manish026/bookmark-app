import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:test/test.dart';

Bookmark _bm(String id) => Bookmark(
  id: id,
  url: 'https://e.com/$id',
  normalizedUrl: 'https://e.com/$id',
  source: BookmarkSource.web,
  title: 'Title $id',
  metadataStatus: MetadataStatus.complete,
  status: BookmarkStatus.unread,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  savedFrom: SavedFrom.add,
);

void main() {
  LinkGroup group(List<String> links) => (en: 'E', hi: 'H', links: links);
  Topic topic(String id, List<String> links) =>
      Topic(id: id, en: 'E', hi: 'H', links: links);

  void ids() {
    test('a topic keeps its id while links come and go', () {
      final known = [
        topic('t1', ['a', 'b']),
        topic('t2', ['c', 'd', 'e']),
      ];
      final found = topicsFrom([
        group(['c', 'd', 'x']),
        group(['b', 'a', 'y']),
        group(['p', 'q']),
      ], known);
      expect([for (final t in found.take(2)) t.id], ['t2', 't1']);
      expect(found.last.id, startsWith('topic-'));
      expect(found.first.links, ['c', 'd', 'x']);
    });

    test('one shared link does not hand on the piece', () {
      final found = topicsFrom(
        [
          group(['x', 'a']),
        ],
        [
          topic('t1', ['a', 'b', 'c']),
        ],
      );
      expect(found.single.id, isNot('t1'));
    });

    test('a new topic never gets the id of one that went away', () {
      final old = topicsFrom([
        group(['a', 'b']),
      ], []);
      final found = topicsFrom([
        group(['a', 'x']),
      ], []);
      expect(found.single.id, isNot(old.single.id));
    });

    test('a split topic never gives two topics one id', () {
      final found = topicsFrom(
        [
          group(['a', 'b']),
          group(['c', 'd']),
        ],
        [
          topic('topic-c', ['a', 'b', 'c']),
        ],
      );
      expect({for (final t in found) t.id}, hasLength(2));
      expect(found.first.id, 'topic-c');
    });
  }

  ids();

  late FakeTopicService service;
  late InMemoryTopicStore store;
  setUp(() {
    service = FakeTopicService();
    store = InMemoryTopicStore();
  });
  Future<Result<Lesson>> write(List<String> ids) => WriteTopicPiece(
    service: service,
    store: store,
  )([for (final id in ids) _bm(id)], LessonLanguage.en);

  test('reads each link once, also for a later update', () async {
    await write(['a', 'b']);
    await write(['c', 'a', 'b']);
    expect(service.read, ['a', 'b', 'c']);
    expect(service.pieces.last, ['c', 'a', 'b']);
  });

  test('lists unread links last, so references stay right', () async {
    service.unreadable['a'] = const InvalidInput('private');
    final lesson = (await write(['a', 'b', 'c'])).valueOrNull!;
    expect(
      [for (final s in lesson.sources) (s.id, s.used)],
      [('b', true), ('c', true), ('a', false)],
    );
    for (final part in lesson.parts) {
      expect(part.text, 'text ${lesson.sources[part.refs.single].id}');
    }
    final copy = Lesson.fromJson(lesson.toJson());
    expect(copy.toJson(), lesson.toJson());
    expect(copy.title, 'All about maize');
  });

  test('needs two readable links and says when trying again helps', () async {
    service.unreadable['a'] = const InvalidInput('private');
    expect((await write(['a', 'b'])).failureOrNull, isA<InvalidInput>());
    service.unreadable['c'] = const Offline('busy');
    expect((await write(['a', 'b', 'c'])).failureOrNull, isA<Offline>());
    expect(service.pieces, isEmpty);
  });

  test('uses six links at most', () async {
    await write([for (var i = 0; i < 9; i++) '$i']);
    expect(service.pieces.single, ['0', '1', '2', '3', '4', '5']);
  });
}
