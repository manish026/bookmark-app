import 'package:bookmarks_domain/src/bookmark_repository.dart';

/// Canonical form of user tags.
abstract final class TagNormalizer {
  /// Most tags kept by [normalizeAll].
  static const maxTags = maxTagsPerBookmark;

  /// Longest tag, in UTF-16 code units (the unit the security rules count).
  static const maxLength = maxTagLength;

  static final _whitespace = RegExp(r'\s+');

  /// Commas become spaces, then: trim, strip one leading `#`, collapse
  /// inner whitespace to one space, lowercase. Null when the result is
  /// empty or longer than [maxLength] (checked after lowercasing, which can
  /// lengthen a string).
  static String? normalize(String raw) {
    var tag = raw.replaceAll(',', ' ').trim();
    if (tag.startsWith('#')) tag = tag.substring(1);
    tag = tag.trim().replaceAll(_whitespace, ' ').toLowerCase();
    if (tag.isEmpty || tag.length > maxLength) return null;
    return tag;
  }

  /// Normalises each tag, drops invalid ones, removes duplicates keeping
  /// the first occurrence, and keeps at most [maxTags].
  static List<String> normalizeAll(Iterable<String> raw) {
    final seen = <String>{};
    for (final r in raw) {
      if (seen.length == maxTags) break;
      final tag = normalize(r);
      if (tag != null) seen.add(tag);
    }
    return seen.toList();
  }
}
