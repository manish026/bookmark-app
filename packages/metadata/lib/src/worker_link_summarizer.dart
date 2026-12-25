import 'dart:async';
import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:http/http.dart' as http;
import 'package:metadata/src/article_reader.dart';

/// [LinkSummarizer] over the project's Cloudflare Worker (`worker/`), which
/// holds the model keys. The app sends the page's title and public text, or a
/// YouTube video's id: the Worker has its transcript read.
final class WorkerLinkSummarizer implements LinkSummarizer {
  /// Creates a summarizer for the Worker at [endpoint] (its base URL).
  WorkerLinkSummarizer({
    required Uri endpoint,
    required http.Client client,
    required ArticleReader reader,
    this.timeout = const Duration(seconds: 100),
  }) : _url = endpoint.resolve('/summarize'),
       _client = client,
       _reader = reader;

  /// Below this the page's title and description are sent instead.
  static const _shortArticle = 200;

  /// The Worker refuses less than this.
  static const _minText = 40;

  final Uri _url;
  final http.Client _client;
  final ArticleReader _reader;

  /// Time budget for the service's answer.
  final Duration timeout;

  @override
  Future<Result<LinkSummary>> summarize(Bookmark bookmark) async {
    try {
      final Map<String, Object?> source;
      if (bookmark.source == BookmarkSource.youtube) {
        final video = youTubeVideoId(Uri.parse(bookmark.normalizedUrl));
        // A channel or playlist says nothing itself.
        if (video == null) return const Result.err(InvalidInput('No video'));
        source = {'video': video};
      } else {
        final read = await _reader.read(Uri.parse(bookmark.normalizedUrl));
        final article = read ?? '';
        final text = article.length >= _shortArticle
            ? article
            : [
                ?bookmark.title,
                ?bookmark.description,
                if (article.isNotEmpty) article,
              ].join('\n');
        if (text.trim().length < _minText) {
          // A page that did not load may load next time; one that did load
          // and is this short will not get longer.
          return read == null
              ? const Result.err(Unknown('Page could not be read'))
              : const Result.err(InvalidInput('Not enough text'));
        }
        source = {'text': text};
      }
      final response = await _client
          .post(
            _url,
            headers: {'content-type': 'application/json; charset=utf-8'},
            body: jsonEncode({'title': bookmark.title ?? '', ...source}),
          )
          .timeout(timeout);
      return switch (response.statusCode) {
        200 => _parse(utf8.decode(response.bodyBytes)),
        422 => const Result.err(InvalidInput('Not enough text')),
        429 || 503 || 504 => const Result.err(Offline('Summaries are busy')),
        final code => Result.err(Unknown('Summary service: $code')),
      };
    } on TimeoutException {
      return const Result.err(Offline('Summary service timed out'));
    } on http.ClientException {
      return const Result.err(Offline('Summary service unreachable'));
    } on Object catch (e) {
      return Result.err(Unknown('Summary failed: ${e.runtimeType}'));
    }
  }

  Result<LinkSummary> _parse(String body) {
    if (jsonDecode(body)
        case {
              'summary':
                  {'en': final String en} && final Map<String, Object?> summary,
            } &&
            final Map<String, Object?> reply
        when en.isNotEmpty) {
      final hi = summary['hi'];
      final tags = reply['tags'];
      return Result.ok(
        LinkSummary(
          en: en,
          hi: hi is String && hi.isNotEmpty ? hi : null,
          tags: tags is List<Object?> ? tags.whereType<String>().toList() : [],
        ),
      );
    }
    return const Result.err(Unknown('Unexpected summary reply'));
  }
}

/// The id of the video at [url], in any of YouTube's address forms.
String? youTubeVideoId(Uri url) {
  final path = url.pathSegments;
  final id = switch (path) {
    ['watch'] => url.queryParameters['v'],
    ['shorts' || 'live' || 'embed', final id, ...] => id,
    [final id] when url.host == 'youtu.be' => id,
    _ => null,
  };
  return id != null && RegExp(r'^[\w-]{11}$').hasMatch(id) ? id : null;
}
