import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:html/parser.dart' show parseFragment;

/// Max characters kept for a title.
const int maxTitleLength = 300;

/// Max characters kept for a description.
const int maxDescriptionLength = 1000;

/// Max characters kept for an image URL.
const int maxImageUrlLength = 2048;

/// The value when it is a string, otherwise null.
String? asString(Object? value) => value is String ? value : null;

/// Decodes HTML entities in plain text (for example from JSON payloads).
String decodeEntities(String text) =>
    parseFragment(text.replaceAll('<', '&lt;')).text ?? text;

/// Collapses whitespace, trims and caps to [maxLength] characters. Returns
/// null for null or blank input.
String? cleanText(String? text, int maxLength) {
  if (text == null) return null;
  final collapsed = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (collapsed.isEmpty) return null;
  if (collapsed.length <= maxLength) return collapsed;
  var end = maxLength;
  final last = collapsed.codeUnitAt(end - 1);
  if (last >= 0xD800 && last <= 0xDBFF) end--; // do not split a surrogate pair
  return collapsed.substring(0, end).trimRight();
}

/// Resolves [raw] against [base] and returns it only when it is an absolute
/// http(s) URL of a sane length.
String? absoluteHttpUrl(String? raw, Uri base) {
  final trimmed = raw?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  final Uri resolved;
  try {
    resolved = base.resolve(trimmed);
  } on FormatException {
    return null;
  }
  if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
  if (resolved.host.isEmpty) return null;
  final text = resolved.toString();
  return text.length > maxImageUrlLength ? null : text;
}

/// Builds cleaned [Metadata], or null when there is no title, description or
/// image (a site name alone is not useful).
Metadata? buildMetadata({
  String? title,
  String? description,
  String? imageUrl,
  String? siteName,
}) {
  final cleanTitle = cleanText(title, maxTitleLength);
  final cleanDescription = cleanText(description, maxDescriptionLength);
  if (cleanTitle == null && cleanDescription == null && imageUrl == null) {
    return null;
  }
  return Metadata(
    title: cleanTitle,
    description: cleanDescription,
    imageUrl: imageUrl,
    siteName: cleanText(siteName, maxTitleLength),
  );
}
