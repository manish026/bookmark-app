import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:metadata/src/safe_getter.dart';
import 'package:metadata/src/strategies/metadata_strategy.dart';
import 'package:metadata/src/text_clean.dart';

/// YouTube via the public oEmbed endpoint (no API key, no page scrape).
final class YouTubeStrategy implements MetadataStrategy {
  /// Creates a [YouTubeStrategy].
  const YouTubeStrategy();

  @override
  bool appliesTo(Uri url) {
    final host = url.host.toLowerCase();
    return host == 'youtu.be' ||
        host == 'youtube.com' ||
        host.endsWith('.youtube.com');
  }

  @override
  Future<Metadata?> fetch(Uri url, SafeGetter getter) async {
    final endpoint = Uri.https('www.youtube.com', '/oembed', {
      'url': url.toString(),
      'format': 'json',
    });
    final page = await getter.get(endpoint, accept: 'application/json');
    if (page == null) return null;
    final json = jsonDecode(page.body);
    if (json is! Map<String, Object?>) return null;

    final title = asString(json['title']);
    final author = asString(json['author_name']);
    return buildMetadata(
      title: title == null ? null : decodeEntities(title),
      description: author == null ? null : decodeEntities(author),
      imageUrl: absoluteHttpUrl(asString(json['thumbnail_url']), endpoint),
      siteName: 'YouTube',
    );
  }
}
