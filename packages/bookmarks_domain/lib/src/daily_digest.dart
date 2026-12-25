import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:core/core.dart';

/// A saved link as the daily digest needs it.
final class DigestLink {
  /// Creates a [DigestLink].
  const DigestLink({
    required this.url,
    required this.title,
    this.text = '',
    this.tags = const [],
  });

  /// The digest's view of [bookmark]: its summary if the user asked for one,
  /// otherwise the page's own description.
  factory DigestLink.of(Bookmark bookmark) => DigestLink(
    url: bookmark.normalizedUrl,
    title: bookmark.title ?? bookmark.siteName ?? bookmark.normalizedUrl,
    text: bookmark.summary ?? bookmark.description ?? '',
    tags: bookmark.tags,
  );

  /// Reads what [toJson] wrote.
  factory DigestLink.fromJson(Map<String, Object?> json) => DigestLink(
    url: json['url']! as String,
    title: json['title']! as String,
    text: json['text'] as String? ?? '',
    tags: [...(json['tags'] as List<Object?>? ?? const []).cast<String>()],
  );

  /// Address to open.
  final String url;

  /// Title shown.
  final String title;

  /// Short text about the page, possibly empty.
  final String text;

  /// The link's tags.
  final List<String> tags;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'url': url,
    'title': title,
    'text': text,
    'tags': tags,
  };
}

/// Links of one day that belong together.
final class DigestTopic {
  /// Creates a [DigestTopic].
  const DigestTopic({
    required this.name,
    required this.links,
    this.en,
    this.hi,
  });

  /// Reads what [toJson] wrote.
  factory DigestTopic.fromJson(Map<String, Object?> json) => DigestTopic(
    name: json['name']! as String,
    en: json['en'] as String?,
    hi: json['hi'] as String?,
    links: [
      for (final l in json['links']! as List<Object?>)
        DigestLink.fromJson((l! as Map).cast<String, Object?>()),
    ],
  );

  /// Topic name, such as "AI" or "Travel".
  final String name;

  /// What the links are about together, in English; null without the service.
  final String? en;

  /// The same in Hindi.
  final String? hi;

  /// Its links, never empty.
  final List<DigestLink> links;

  /// JSON form.
  Map<String, Object?> toJson() => {
    'name': name,
    'en': en,
    'hi': hi,
    'links': [for (final l in links) l.toJson()],
  };
}

/// Groups a day's links by topic. Implemented by the `metadata` package.
abstract interface class DigestWriter {
  /// Never throws. Every link is in exactly one topic.
  Future<Result<List<DigestTopic>>> write(List<DigestLink> links);
}

/// Most links in one digest; the newest are kept.
const maxDigestLinks = 40;

/// The next time after [now] that the clock shows [hour]:[minute]. A digest
/// covers the links saved in the day before it.
DateTime nextDigestAt(DateTime now, {int hour = 20, int minute = 0}) {
  final today = DateTime(now.year, now.month, now.day, hour, minute);
  return today.isAfter(now)
      ? today
      : DateTime(now.year, now.month, now.day + 1, hour, minute);
}

/// The bookmarks saved in the day before [due], newest first.
List<DigestLink> digestLinks(Iterable<Bookmark> bookmarks, DateTime due) {
  final from = DateTime(due.year, due.month, due.day - 1, due.hour, due.minute);
  final day = [
    for (final b in bookmarks)
      if (!b.createdAt.isBefore(from) && b.createdAt.isBefore(due)) b,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  return [for (final b in day.take(maxDigestLinks)) DigestLink.of(b)];
}

/// Groups without the service: by each link's first tag, the rest as "Other".
List<DigestTopic> topicsFromTags(List<DigestLink> links) {
  final groups = <String, List<DigestLink>>{};
  for (final link in links) {
    (groups[link.tags.firstOrNull ?? 'Other'] ??= []).add(link);
  }
  return [
    for (final MapEntry(:key, :value) in groups.entries)
      DigestTopic(name: key, links: value),
  ]..sort((a, b) => b.links.length.compareTo(a.links.length));
}
