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
  final article = 'Agents work in small steps. ' * 20;
  final ok = {
    'summary': {'en': 'Short.', 'hi': 'छोटा।'},
    'tags': ['ai', 3],
  };
  late List<http.Request> requests;
  setUp(() => requests = []);

  WorkerLinkSummarizer make(
    http.Response Function() respond, {
    String? text,
    String base = 'https://w.example/',
  }) => WorkerLinkSummarizer(
    endpoint: Uri.parse(base),
    client: MockClient((r) async {
      requests.add(r);
      return respond();
    }),
    reader: _Reader(text),
  );

  test('sends title and text, reads the reply', () async {
    final result = await make(
      () => jsonResponse(jsonEncode(ok)),
      text: article,
    ).summarize(_bm(title: 'T'));
    final s = result.valueOrNull!;
    expect((s.en, s.hi), ('Short.', 'छोटा।'));
    expect(s.tags, ['ai']);
    expect(requests.single.url.toString(), 'https://w.example/summarize');
    expect(jsonDecode(requests.single.body), {'title': 'T', 'text': article});
  });

  test('uses title and description when the page has little text', () async {
    await make(() => jsonResponse(jsonEncode(ok))).summarize(
      _bm(
        title: 'A long enough title',
        description: 'And a description with more text',
      ),
    );
    expect(
      (jsonDecode(requests.single.body) as Map)['text'],
      'A long enough title\nAnd a description with more text',
    );
  });

  test('does not call the service without enough text', () async {
    Future<Failure?> failure(String? text) async => (await make(
      () => jsonResponse('{}'),
      text: text,
    ).summarize(_bm(title: 'T'))).failureOrNull;
    expect(await failure('Tiny page'), isA<InvalidInput>());
    // Not loaded (blocked, busy site): worth another try later.
    expect(await failure(null), isA<Unknown>());
    expect(requests, isEmpty);
  });

  test(
    'sends only the id of a video, and never guesses from its title',
    () async {
      Future<Result<LinkSummary>> run(String url) => make(
        () => jsonResponse(jsonEncode(ok)),
        text: article,
      ).summarize(_bm(title: 'T', url: url, source: BookmarkSource.youtube));
      expect(
        (await run('https://www.youtube.com/watch?v=aircAruvnKk')).isOk,
        isTrue,
      );
      expect(jsonDecode(requests.single.body), {
        'title': 'T',
        'video': 'aircAruvnKk',
      });
      final channel = await run('https://www.youtube.com/@3blue1brown');
      expect(channel.failureOrNull, isA<InvalidInput>());
      expect(requests, hasLength(1));
    },
  );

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

  test('maps answers to failures', () async {
    Future<Failure?> failure(int status, [String body = '{}']) async =>
        (await make(
          () => jsonResponse(body, status: status),
          text: article,
        ).summarize(_bm())).failureOrNull;
    expect(await failure(429), isA<Offline>());
    expect(await failure(503), isA<Offline>());
    expect(await failure(504), isA<Offline>());
    expect(await failure(422), isA<InvalidInput>());
    expect(await failure(502), isA<Unknown>());
    expect(await failure(200, 'nope'), isA<Unknown>());
    expect(await failure(200, '{"summary":{"en":""}}'), isA<Unknown>());
  });

  test('a network error is Offline', () async {
    final r = await make(
      () => throw http.ClientException('down'),
      text: article,
    ).summarize(_bm());
    expect(r.failureOrNull, isA<Offline>());
  });
}
