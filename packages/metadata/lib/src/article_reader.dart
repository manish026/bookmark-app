import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;
import 'package:http/http.dart' as http;
import 'package:metadata/src/host_check.dart';
import 'package:metadata/src/http_metadata_fetcher.dart';
import 'package:metadata/src/safe_client.dart';
import 'package:metadata/src/safe_getter.dart';
import 'package:metadata/src/strategies/youtube_strategy.dart';
import 'package:metadata/src/text_clean.dart';
import 'package:metadata/src/url_safety.dart';

/// Most characters of a page kept for summarising (the service's own cap).
const int maxArticleLength = 12000;

/// Reads the main text of a page.
abstract interface class ArticleReader {
  /// The readable text, one line per block; null when there is none. Never
  /// throws.
  Future<String?> read(Uri url);
}

/// [ArticleReader] over HTTP, under the same safety rules as
/// [HttpMetadataFetcher]. Sends no cookies, so it only sees public pages.
final class HttpArticleReader implements ArticleReader {
  /// Creates a reader. Build [client] with `createSafeHttpClient`.
  HttpArticleReader(
    http.Client client, {
    this.timeout = const Duration(seconds: 15),
    this.maxBytes = 2 * 1024 * 1024,
    HostResolver resolver = systemResolve,
  }) : _client = client,
       _resolver = resolver;

  final http.Client _client;
  final HostResolver _resolver;

  /// Time budget for one [read].
  final Duration timeout;

  /// Most bytes read; longer pages are cut.
  final int maxBytes;

  @override
  Future<String?> read(Uri url) async {
    try {
      if (!isSafeUrl(url)) return null;
      final page = await SafeGetter(
        client: _client,
        deadline: DateTime.now().add(timeout),
        maxBytes: maxBytes,
        maxRedirects: 5,
        userAgent: defaultUserAgent,
        resolver: _resolver,
      ).get(url);
      if (page == null) return null;
      final type = page.contentType?.toLowerCase() ?? 'text/html';
      if (!type.contains('html')) return null;
      return const YouTubeStrategy().appliesTo(url)
          ? _videoDescription(page.body)
          : _article(page.body);
    } on Object {
      return null;
    }
  }

  /// A YouTube page has no article; its player data holds the description.
  static String? _videoDescription(String body) {
    final match = RegExp(r'"shortDescription":("(?:[^"\\]|\\.)*")')
        .firstMatch(body);
    if (match == null) return null;
    return cleanText(asString(jsonDecode(match[1]!)), maxArticleLength);
  }

  static String? _article(String body) {
    final document = parse(body);
    for (final e in document.querySelectorAll(_noise)) {
      e.remove();
    }
    for (final selector in ['article', 'main', '[role=main]']) {
      final element = document.querySelector(selector);
      final text = element == null ? '' : _text(element);
      if (text.length >= 200) return _cap(text);
    }
    final text = _text(document.body ?? document.documentElement!);
    return text.isEmpty ? null : _cap(text);
  }

  static const _noise =
      'script, style, noscript, template, svg, iframe, nav, header, footer, '
      'aside, form, button, [hidden], [aria-hidden=true]';

  static const _blocks = {
    'p', 'div', 'section', 'article', 'main', 'li', 'ul', 'ol', 'br', 'tr', //
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'blockquote', 'pre', 'table', 'dd',
    'dt', 'figure', 'figcaption', 'hr',
  };

  /// Text under [root], one line per block element.
  static String _text(Element root) {
    final out = StringBuffer();
    void walk(Node node) {
      if (node is Text) {
        out.write(node.data.replaceAll(RegExp(r'\s+'), ' '));
      } else if (node is Element) {
        final block = _blocks.contains(node.localName);
        if (block) out.write('\n');
        node.nodes.forEach(walk);
        if (block) out.write('\n');
      }
    }

    walk(root);
    return out
        .toString()
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
  }

  static String _cap(String text) {
    if (text.length <= maxArticleLength) return text;
    var end = maxArticleLength;
    final last = text.codeUnitAt(end - 1);
    if (last >= 0xD800 && last <= 0xDBFF) end--; // keep surrogate pairs whole
    return text.substring(0, end);
  }
}
