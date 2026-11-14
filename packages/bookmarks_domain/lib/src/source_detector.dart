import 'package:bookmarks_domain/src/bookmark.dart';

/// Maps a URL host to a [BookmarkSource].
abstract final class SourceDetector {
  /// Classifies [host] (any case; subdomains of known sites match).
  static BookmarkSource fromHost(String host) {
    final h = host.toLowerCase();
    if (_isOrSub(h, 'youtube.com') || h == 'youtu.be') {
      return BookmarkSource.youtube;
    }
    if (_isOrSub(h, 'reddit.com') || h == 'redd.it') {
      return BookmarkSource.reddit;
    }
    if (_isOrSub(h, 'instagram.com')) return BookmarkSource.instagram;
    if (_isOrSub(h, 'substack.com')) return BookmarkSource.substack;
    if (_isOrSub(h, 'x.com') || _isOrSub(h, 'twitter.com')) {
      return BookmarkSource.x;
    }
    return BookmarkSource.web;
  }

  static bool _isOrSub(String host, String domain) =>
      host == domain || host.endsWith('.$domain');
}
