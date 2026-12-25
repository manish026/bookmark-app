import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:metadata/metadata.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  HttpArticleReader reader(http.Response response, {List<Uri>? calls}) =>
      HttpArticleReader(
        MockClient((r) async {
          calls?.add(r.url);
          return response;
        }),
        resolver: publicResolver,
      );
  final url = Uri.parse('https://example.com/a');

  test('reads the article and leaves out menus, scripts and footers', () async {
    final text = await reader(
      htmlResponse(
        '<body><nav><p>Menu</p></nav><article><h1>Title</h1>'
        '<p>First  <b>bold</b> line.</p><script>evil()</script>'
        '<ul><li><p>Point</p></li></ul></article>'
        '<footer><p>Legal</p></footer></body>',
      ),
    ).read(url);
    expect(text, 'Title\nFirst bold line.\nPoint');
  });

  test('falls back to the whole body when the article is tiny', () async {
    final long = 'Real content here. ' * 20;
    final text = await reader(
      htmlResponse('<body><article><p>Ad</p></article><p>$long</p></body>'),
    ).read(url);
    expect(text, contains('Real content here.'));
  });

  test('caps the text without splitting an emoji', () async {
    final text = await reader(
      htmlResponse('<p>${'a' * (maxArticleLength - 1)}😀</p>'),
    ).read(url);
    expect(text, 'a' * (maxArticleLength - 1));
  });

  test('names itself to Wikipedia only', () async {
    final agents = <String?>[];
    final reader = HttpArticleReader(
      MockClient((r) async {
        agents.add(r.headers['user-agent']);
        return htmlResponse('<p>x</p>');
      }),
      resolver: publicResolver,
    );
    await reader.read(Uri.parse('https://en.wikipedia.org/wiki/Dal'));
    await reader.read(Uri.parse('https://notwikipedia.org/'));
    expect(agents.first, startsWith('BookmarksApp/'));
    expect(agents.last, startsWith('Mozilla/'));
  });

  test('reads a YouTube description', () async {
    final text = await reader(
      htmlResponse(
        r'<script>var x = {"shortDescription":"Line \"one\"\nTwo"};</script>',
      ),
    ).read(Uri.parse('https://www.youtube.com/watch?v=1'));
    expect(text, 'Line "one" Two');
  });

  test('empty for other content; null for errors, private addresses', () async {
    expect(
      await reader(
        http.Response('x', 200, headers: {'content-type': 'application/pdf'}),
      ).read(url),
      isEmpty,
    );
    expect(await reader(htmlResponse('no', status: 500)).read(url), isNull);
    final calls = <Uri>[];
    expect(
      await reader(
        htmlResponse('<p>x</p>'),
        calls: calls,
      ).read(Uri.parse('http://192.168.1.1/')),
      isNull,
    );
    expect(calls, isEmpty);
  });
}
