import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:metadata/metadata.dart';
import 'package:test/test.dart';

import 'support.dart';

class _Reader implements ArticleReader {
  _Reader(this.text);
  final String? text;
  @override
  Future<String?> read(Uri url) async => text;
}

Bookmark _bm({
  String? title,
  String? description,
  BookmarkSource source = BookmarkSource.web,
  String url = 'https://example.com/a',
}) => Bookmark(
  id: 'a',
  url: url,
  normalizedUrl: url,
  source: source,
  title: title,
  description: description,
  metadataStatus: MetadataStatus.complete,
  status: BookmarkStatus.unread,
  createdAt: DateTime.utc(2026),
  updatedAt: DateTime.utc(2026),
  savedFrom: SavedFrom.add,
);

void main() {
  const en = LessonLanguage.en;
  const hi = LessonLanguage.hi;
  final article = 'Agents work in small steps. ' * 20;
  Map<String, Object?> reply({String? source}) => {
    'parts': [
      {'text': 'एक', 'sig': 's1'},
      {'text': 'दो', 'sig': 's2'},
    ],
    'tags': ['ai', 3],
    'source': source,
  };
  late List<http.Request> requests;
  setUp(() => requests = []);
  Map<String, Object?> sent() =>
      jsonDecode(requests.single.body) as Map<String, Object?>;

  WorkerLessonService make(http.Response Function() respond, {String? text}) =>
      WorkerLessonService(
        endpoint: Uri.parse('https://w.example/'),
        client: MockClient((r) async {
          requests.add(r);
          return respond();
        }),
        reader: _Reader(text),
      );

  test('sends the page and keeps its text with the lesson', () async {
    final lesson = (await make(
      () => jsonResponse(jsonEncode(reply())),
      text: article,
    ).write(_bm(title: 'T'), hi)).valueOrNull!;
    expect(requests.single.url.toString(), 'https://w.example/lesson');
    expect(sent(), {'title': 'T', 'text': article, 'lang': 'hi'});
    expect([for (final p in lesson.parts) p.text], ['एक', 'दो']);
    expect((lesson.language, lesson.source), (hi, article));
    expect(lesson.tags, ['ai']);
  });

  test('uses title and description when the page has little text', () async {
    await make(() => jsonResponse(jsonEncode(reply()))).write(
      _bm(
        title: 'A long enough title',
        description: 'And a description with more text. ' * 10,
      ),
      en,
    );
    expect(
      sent()['text'],
      'A long enough title\n${'And a description with more text. ' * 10}',
    );
  });

  test('sends only the id of a video, and keeps its notes', () async {
    final service = make(
      () => jsonResponse(jsonEncode(reply(source: 'notes'))),
      text: article,
    );
    Future<Result<Lesson>> write(String url) =>
        service.write(_bm(url: url, source: BookmarkSource.youtube), en);
    final ok = await write('https://www.youtube.com/watch?v=aircAruvnKk');
    expect(ok.valueOrNull!.source, 'notes');
    expect(sent(), {'title': '', 'video': 'aircAruvnKk', 'lang': 'en'});
    final channel = await write('https://www.youtube.com/@3blue1brown');
    expect(channel.failureOrNull, isA<InvalidInput>());
    expect(requests, hasLength(1));
  });

  test('youTubeVideoId reads every address form', () {
    for (final url in [
      'https://www.youtube.com/watch?v=aircAruvnKk&t=3',
      'https://youtu.be/aircAruvnKk?si=x',
      'https://youtube.com/shorts/aircAruvnKk',
      'https://www.youtube.com/live/aircAruvnKk',
    ]) {
      expect(youTubeVideoId(Uri.parse(url)), 'aircAruvnKk', reason: url);
    }
    expect(youTubeVideoId(Uri.parse('https://youtu.be/short')), isNull);
    expect(youTubeVideoId(Uri.parse('https://www.youtube.com/')), isNull);
  });

  test('does not call the service without enough text', () async {
    Future<Failure?> failure(String? text) async => (await make(
      () => jsonResponse('{}'),
      text: text,
    ).write(_bm(title: 'T'), en)).failureOrNull;
    expect(await failure('Tiny page'), isA<InvalidInput>());
    // Not loaded (blocked, busy site): worth another try later.
    expect(await failure(null), isA<Unknown>());
    expect(requests, isEmpty);
  });

  test('speaks a part with its signature', () async {
    const part = LessonPart(text: 'एक', signature: 's1');
    final result = await make(() => http.Response.bytes([1, 2], 200))
        .speak(part, hi);
    expect(result.valueOrNull, [1, 2]);
    expect(requests.single.url.toString(), 'https://w.example/speak');
    expect(sent(), {'text': 'एक', 'sig': 's1', 'lang': 'hi'});
  });

  test('maps answers to failures', () async {
    Future<Failure?> write(int status, [String body = '{}']) async =>
        (await make(
          () => jsonResponse(body, status: status),
          text: article,
        ).write(_bm(), en)).failureOrNull;
    expect(await write(429), isA<PermissionDenied>());
    expect(await write(503), isA<Offline>());
    expect(await write(504), isA<Offline>());
    expect(await write(422), isA<InvalidInput>());
    expect(await write(502), isA<Unknown>());
    expect(await write(200, 'nope'), isA<Unknown>());
    expect(await write(200, '{"parts":[]}'), isA<Unknown>());
    Future<Failure?> speak(http.Response Function() respond) async =>
        (await make(
          respond,
        ).speak(const LessonPart(text: 'x', signature: 's'), en)).failureOrNull;
    expect(await speak(() => http.Response('', 403)), isA<InvalidInput>());
    expect(await speak(() => http.Response('', 200)), isA<Unknown>());
    expect(await speak(() => throw http.ClientException('x')), isA<Offline>());
  });

  group('topics', () {
    final a = _bm(title: 'A', description: 'about a');

    test('groups links by their ids', () async {
      final groups = (await make(
        () => jsonResponse(
          jsonEncode({
            'groups': [
              {
                'name': {'en': 'Maize', 'hi': 'मक्का'},
                'links': [1, 0],
              },
            ],
          }),
        ),
      ).group([a, a])).valueOrNull!;
      expect(groups.single.links, ['a', 'a']);
      expect(groups.single.hi, 'मक्का');
      expect((sent()['links']! as List<Object?>).first, {
        'title': 'A',
        'text': 'about a',
      });
    });

    test('a position that does not exist is a failure, not a crash', () async {
      final result = await make(
        () => jsonResponse(
          '{"groups":[{"name":{"en":"M","hi":"M"},"links":[0,7]}]}',
        ),
      ).group([a, a]);
      expect(result.isOk, isFalse);
    });

    test('takes notes on a page', () async {
      final notes = await make(
        () => jsonResponse('{"notes":"short"}'),
        text: article,
      ).notes(a);
      expect(notes.valueOrNull, 'short');
      expect(requests.single.url.path, '/notes');
      expect(sent(), {'title': 'A', 'text': article});
    });

    test('combines notes and refuses references to nowhere', () async {
      String piece(int ref) => jsonEncode({
        'title': 'All',
        'parts': [
          {
            'text': 't',
            'sig': 's',
            'heading': 'H',
            'refs': [ref],
          },
        ],
      });
      final sources = [(link: a, notes: 'n1'), (link: a, notes: 'n2')];
      final good = (await make(
        () => jsonResponse(piece(1)),
      ).combine(sources, en)).valueOrNull!;
      expect((good.title, good.parts.single.heading), ('All', 'H'));
      expect(good.parts.single.refs, [1]);
      final bad = await make(() => jsonResponse(piece(2))).combine(sources, en);
      expect(bad.isOk, isFalse);
    });
  });
}
