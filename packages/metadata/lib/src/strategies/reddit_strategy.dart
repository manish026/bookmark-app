import 'dart:convert';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:metadata/src/safe_getter.dart';
import 'package:metadata/src/strategies/metadata_strategy.dart';
import 'package:metadata/src/text_clean.dart';

/// Reddit posts via the public `.json` view of the post URL.
final class RedditStrategy implements MetadataStrategy {
  /// Creates a [RedditStrategy].
  const RedditStrategy();

  @override
  bool appliesTo(Uri url) {
    final host = url.host.toLowerCase();
    return (host == 'reddit.com' || host.endsWith('.reddit.com')) &&
        url.path.contains('/comments/');
  }

  @override
  Future<Metadata?> fetch(Uri url, SafeGetter getter) async {
    final path = url.path.replaceFirst(RegExp(r'/+$'), '');
    final endpoint = Uri(
      scheme: url.scheme,
      host: url.host,
      port: url.hasPort ? url.port : null,
      path: path.endsWith('.json') ? path : '$path.json',
    );
    final page = await getter.get(endpoint, accept: 'application/json');
    if (page == null) return null;

    final post = _firstPost(jsonDecode(page.body));
    if (post == null) return null;

    final title = asString(post['title']);
    final subreddit = asString(post['subreddit_name_prefixed']);
    final thumbnail = asString(post['thumbnail']);
    return buildMetadata(
      title: title == null ? null : decodeEntities(title),
      description: subreddit == null ? null : decodeEntities(subreddit),
      imageUrl: thumbnail != null && thumbnail.startsWith(_httpPrefix)
          ? absoluteHttpUrl(decodeEntities(thumbnail), endpoint)
          : null,
      siteName: 'Reddit',
    );
  }

  static final RegExp _httpPrefix = RegExp('^https?://', caseSensitive: false);

  Map<String, Object?>? _firstPost(Object? root) {
    if (root is! List<Object?> || root.isEmpty) return null;
    final listing = _data(root.first);
    final children = listing?['children'];
    if (children is! List<Object?> || children.isEmpty) return null;
    return _data(children.first);
  }

  Map<String, Object?>? _data(Object? node) {
    if (node is! Map<String, Object?>) return null;
    final data = node['data'];
    return data is Map<String, Object?> ? data : null;
  }
}
