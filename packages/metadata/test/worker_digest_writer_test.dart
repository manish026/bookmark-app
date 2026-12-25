import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:metadata/metadata.dart';
import 'package:test/test.dart';

const _links = [
  DigestLink(url: 'https://a.com/', title: 'Agents', text: 'About agents'),
  DigestLink(url: 'https://b.com/', title: 'Goa'),
];

void main() {
  late http.Request sent;
  Future<Result<List<DigestTopic>>> write(Object reply, [int status = 200]) =>
      WorkerDigestWriter(
        endpoint: Uri.parse('https://w.example'),
        client: MockClient((r) async {
          sent = r;
          return http.Response.bytes(utf8.encode(jsonEncode(reply)), status);
        }),
      ).write(_links);
  Map<String, Object?> topic(String name, List<int> links) => {
    'name': name,
    'summary': {'en': 'E', 'hi': 'ह'},
    'links': links,
  };

  test('sends titles and texts, never addresses, and reads topics', () async {
    final r = await write({
      'topics': [
        topic('Travel', [1]),
        {
          'name': 'AI',
          'summary': null,
          'links': [0],
        },
      ],
    });
    expect(sent.url.path, '/digest');
    expect(sent.body, contains('About agents'));
    expect(sent.body, isNot(contains('a.com')));
    final topics = r.valueOrNull!;
    expect((topics[0].name, topics[0].hi), ('Travel', 'ह'));
    expect(topics[0].links.single.title, 'Goa');
    expect(topics[1].en, isNull);
  });

  test('refuses replies that lose or repeat a link, and errors', () async {
    for (final (reply, status) in [
      (
        {
          'topics': [
            topic('AI', [0]),
          ],
        },
        200,
      ),
      (
        {
          'topics': [
            topic('AI', [0, 1]),
            topic('B', [1]),
          ],
        },
        200,
      ),
      (
        {
          'topics': [
            topic('AI', [0, 1, 7]),
          ],
          'x': 1,
        },
        500,
      ),
      ({'nope': 1}, 200),
      ({'error': 'daily_limit'}, 429),
    ]) {
      expect((await write(reply, status)).isOk, isFalse, reason: '$reply');
    }
  });
}
