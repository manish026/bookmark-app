import 'dart:async';
import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:http/http.dart' as http;

/// [DigestWriter] over the project's Cloudflare Worker: one request for the
/// whole day.
final class WorkerDigestWriter implements DigestWriter {
  /// Creates a writer for the Worker at [endpoint] (its base URL).
  WorkerDigestWriter({
    required Uri endpoint,
    required http.Client client,
    this.timeout = const Duration(seconds: 60),
  }) : _url = endpoint.resolve('/digest'),
       _client = client;

  final Uri _url;
  final http.Client _client;

  /// Time budget for the service's answer.
  final Duration timeout;

  @override
  Future<Result<List<DigestTopic>>> write(List<DigestLink> links) async {
    try {
      final response = await _client
          .post(
            _url,
            headers: {'content-type': 'application/json; charset=utf-8'},
            body: jsonEncode({
              'links': [
                for (final l in links) {'title': l.title, 'text': l.text},
              ],
            }),
          )
          .timeout(timeout);
      if (response.statusCode != 200) {
        return Result.err(Unknown('Digest service: ${response.statusCode}'));
      }
      final reply =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;
      final left = {for (var i = 0; i < links.length; i++) i};
      final topics = <DigestTopic>[];
      for (final t
          in (reply['topics']! as List<Object?>).cast<Map<String, Object?>>()) {
        final summary = t['summary'] as Map<String, Object?>?;
        topics.add(
          DigestTopic(
            name: t['name']! as String,
            en: summary?['en'] as String?,
            hi: summary?['hi'] as String?,
            links: [
              for (final i in t['links']! as List<Object?>)
                if (left.remove(i)) links[i! as int],
            ],
          ),
        );
      }
      return left.isEmpty && topics.every((t) => t.links.isNotEmpty)
          ? Result.ok(topics)
          : const Result.err(Unknown('Digest reply does not match'));
    } on Object catch (e) {
      return Result.err(Unknown('Digest failed: ${e.runtimeType}'));
    }
  }
}
