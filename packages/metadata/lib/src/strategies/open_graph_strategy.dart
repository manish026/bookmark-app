import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:html/parser.dart' show parse;
import 'package:metadata/src/safe_getter.dart';
import 'package:metadata/src/strategies/metadata_strategy.dart';
import 'package:metadata/src/text_clean.dart';

/// Generic strategy: Open Graph, Twitter card, `<title>` and the description
/// meta tag, read from the document head only.
final class OpenGraphStrategy implements MetadataStrategy {
  /// Creates an [OpenGraphStrategy].
  const OpenGraphStrategy();

  @override
  bool appliesTo(Uri url) => true;

  @override
  Future<Metadata?> fetch(Uri url, SafeGetter getter) async {
    final page = await getter.get(url);
    if (page == null || !_isMarkup(page.contentType)) return null;

    final document = parse(_head(page.body));
    final meta = <String, String>{};
    for (final element in document.querySelectorAll('meta')) {
      final key = (element.attributes['property'] ?? element.attributes['name'])
          ?.trim()
          .toLowerCase();
      final content = cleanText(element.attributes['content'], 5000);
      if (key != null && content != null) meta.putIfAbsent(key, () => content);
    }
    final titleTag = document.querySelector('title')?.text;

    return buildMetadata(
      title: meta['og:title'] ?? meta['twitter:title'] ?? titleTag,
      description:
          meta['og:description'] ??
          meta['twitter:description'] ??
          meta['description'],
      imageUrl: absoluteHttpUrl(
        meta['og:image'] ??
            meta['og:image:url'] ??
            meta['og:image:secure_url'] ??
            meta['twitter:image'] ??
            meta['twitter:image:src'],
        page.url,
      ),
      siteName: meta['og:site_name'],
    );
  }

  bool _isMarkup(String? contentType) {
    if (contentType == null) return true;
    final lower = contentType.toLowerCase();
    return lower.contains('html') || lower.contains('xml');
  }

  /// Everything before `</head>` (or `<body>` when the head is never closed).
  String _head(String body) {
    final end = RegExp('</head|<body', caseSensitive: false).firstMatch(body);
    return end == null ? body : body.substring(0, end.start);
  }
}
