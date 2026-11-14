import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:http/http.dart' as http;
import 'package:metadata/src/safe_getter.dart';
import 'package:metadata/src/strategies/metadata_strategy.dart';
import 'package:metadata/src/strategies/open_graph_strategy.dart';
import 'package:metadata/src/strategies/reddit_strategy.dart';
import 'package:metadata/src/strategies/youtube_strategy.dart';
import 'package:metadata/src/url_safety.dart';

/// A browser-like user agent; several sites serve no metadata to unknown
/// clients.
const String defaultUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/17.0 Safari/605.1.15';

/// [MetadataFetcher] over HTTP. Tries per-host strategies first, then the
/// generic Open Graph parser; returns [MetadataUnavailable] when none of them
/// finds anything. Never throws.
final class HttpMetadataFetcher implements MetadataFetcher {
  /// Creates a fetcher that sends requests through [client].
  ///
  /// [timeout] bounds the whole [fetch], [maxBytes] caps each response body
  /// and [maxRedirects] caps redirect hops per request.
  HttpMetadataFetcher(
    this._client, {
    this.timeout = const Duration(seconds: 6),
    this.maxBytes = 512 * 1024,
    this.maxRedirects = 5,
    this.userAgent = defaultUserAgent,
  });

  final http.Client _client;

  /// Overall time budget for one [fetch].
  final Duration timeout;

  /// Max body bytes read per response.
  final int maxBytes;

  /// Max redirects followed per request.
  final int maxRedirects;

  /// Value of the `User-Agent` header.
  final String userAgent;

  /// Strategy table, in priority order. The generic parser must stay last.
  static const List<MetadataStrategy> _strategies = [
    YouTubeStrategy(),
    RedditStrategy(),
    OpenGraphStrategy(),
  ];

  @override
  Future<Result<Metadata>> fetch(Uri url) async {
    try {
      if (!isSafeUrl(url)) {
        return const Result.err(MetadataUnavailable('blocked url'));
      }
      final getter = SafeGetter(
        client: _client,
        deadline: DateTime.now().add(timeout),
        maxBytes: maxBytes,
        maxRedirects: maxRedirects,
        userAgent: userAgent,
      );
      for (final strategy in _strategies) {
        if (!strategy.appliesTo(url)) continue;
        try {
          final metadata = await strategy.fetch(url, getter);
          if (metadata != null && !metadata.isEmpty) {
            return Result.ok(metadata);
          }
        } on Object {
          continue; // a failing strategy falls through to the next one
        }
      }
      return const Result.err(MetadataUnavailable('no metadata found'));
    } on Object catch (error) {
      return Result.err(MetadataUnavailable('$error'));
    }
  }
}
