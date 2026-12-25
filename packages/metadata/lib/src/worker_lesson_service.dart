import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:http/http.dart' as http;
import 'package:metadata/src/article_reader.dart';

/// [LessonService] over the project's Cloudflare Worker (`worker/`), which
/// holds the model keys. The app sends the page's title and public text, or a
/// YouTube video's id: the Worker has its transcript read.
final class WorkerLessonService implements LessonService {
  /// Creates a client for the Worker at [endpoint] (its base URL).
  WorkerLessonService({
    required Uri endpoint,
    required http.Client client,
    required ArticleReader reader,
    this.writeTimeout = const Duration(seconds: 150),
    this.speakTimeout = const Duration(seconds: 50),
  }) : _endpoint = endpoint,
       _client = client,
       _reader = reader;

  /// Below this the page's title and description are sent too.
  static const _shortArticle = 200;

  /// The Worker refuses less than this.
  static const _minText = 40;

  final Uri _endpoint;
  final http.Client _client;
  final ArticleReader _reader;

  /// Time budget for writing a lesson, which may read a video first.
  final Duration writeTimeout;

  /// Time budget for speaking one part.
  final Duration speakTimeout;

  @override
  Future<Result<Lesson>> write(Bookmark bookmark, LessonLanguage language) =>
      _guard(() async {
        final source = await _source(bookmark);
        final failure = source.failureOrNull;
        if (failure != null) return Result.err(failure);
        final sent = source.valueOrNull!;
        final response = await _post('/lesson', {
          'title': bookmark.title ?? '',
          'lang': language.name,
          ...sent,
        }, writeTimeout);
        if (response.statusCode != 200) return Result.err(_failure(response));
        final json =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;
        final lesson = Lesson.fromJson({
          ...json,
          'language': language.name,
          'source': json['source'] ?? sent['text'],
        });
        return lesson.parts.isEmpty
            ? const Result.err(Unknown('Empty lesson'))
            : Result.ok(lesson);
      });

  @override
  Future<Result<Uint8List>> speak(LessonPart part, LessonLanguage language) =>
      _guard(() async {
        final response = await _post('/speak', {
          ...part.toJson(),
          'lang': language.name,
        }, speakTimeout);
        return response.statusCode == 200 && response.bodyBytes.isNotEmpty
            ? Result.ok(response.bodyBytes)
            : Result.err(_failure(response));
      });

  /// What the Worker should teach from: `{'video': id}` or `{'text': …}`.
  Future<Result<Map<String, String>>> _source(Bookmark bookmark) async {
    final url = Uri.parse(bookmark.normalizedUrl);
    if (bookmark.source == BookmarkSource.youtube) {
      final video = youTubeVideoId(url);
      // A channel or playlist says nothing itself.
      return video == null
          ? const Result.err(InvalidInput('No video'))
          : Result.ok({'video': video});
    }
    final read = await _reader.read(url);
    final article = read ?? '';
    final text = article.length >= _shortArticle
        ? article
        : [
            ?bookmark.title,
            ?bookmark.description,
            if (article.isNotEmpty) article,
          ].join('\n');
    if (text.trim().length >= _minText) return Result.ok({'text': text});
    // A page that did not load may load next time; one that did load and is
    // this short will not get longer.
    return read == null
        ? const Result.err(Unknown('Page could not be read'))
        : const Result.err(InvalidInput('Not enough text'));
  }

  Future<http.Response> _post(String path, Object body, Duration timeout) =>
      _client
          .post(
            _endpoint.resolve(path),
            headers: {'content-type': 'application/json; charset=utf-8'},
            body: jsonEncode(body),
          )
          .timeout(timeout);

  static Failure _failure(http.Response response) =>
      switch (response.statusCode) {
        403 || 422 => const InvalidInput('Refused by the lesson service'),
        429 || 503 || 504 => const Offline('Lessons are busy'),
        final code => Unknown('Lesson service: $code'),
      };

  static Future<Result<T>> _guard<T>(Future<Result<T>> Function() run) async {
    try {
      return await run();
    } on TimeoutException {
      return const Result.err(Offline('Lesson service timed out'));
    } on http.ClientException {
      return const Result.err(Offline('Lesson service unreachable'));
    } on Object catch (e) {
      return Result.err(Unknown('Lesson failed: ${e.runtimeType}'));
    }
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
