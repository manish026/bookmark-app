import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:test/test.dart';

void main() {
  const cases = <String, BookmarkSource>{
    'youtube.com': BookmarkSource.youtube,
    'www.youtube.com': BookmarkSource.youtube,
    'm.youtube.com': BookmarkSource.youtube,
    'youtu.be': BookmarkSource.youtube,
    'reddit.com': BookmarkSource.reddit,
    'www.reddit.com': BookmarkSource.reddit,
    'old.reddit.com': BookmarkSource.reddit,
    'redd.it': BookmarkSource.reddit,
    'instagram.com': BookmarkSource.instagram,
    'www.instagram.com': BookmarkSource.instagram,
    'foo.substack.com': BookmarkSource.substack,
    'substack.com': BookmarkSource.substack,
    'x.com': BookmarkSource.x,
    'www.x.com': BookmarkSource.x,
    'twitter.com': BookmarkSource.x,
    'mobile.twitter.com': BookmarkSource.x,
    'example.com': BookmarkSource.web,
    'notyoutube.com': BookmarkSource.web,
    'fakex.com': BookmarkSource.web,
    'youtube.com.evil.io': BookmarkSource.web,
  };

  for (final entry in cases.entries) {
    test('${entry.key} -> ${entry.value.name}', () {
      expect(SourceDetector.fromHost(entry.key), entry.value);
    });
  }

  test('host matching is case-insensitive', () {
    expect(SourceDetector.fromHost('WWW.YouTube.COM'), BookmarkSource.youtube);
  });
}
