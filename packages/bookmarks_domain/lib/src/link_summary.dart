import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:core/core.dart';

/// A machine-written summary of a saved page.
final class LinkSummary {
  /// Creates a [LinkSummary].
  const LinkSummary({required this.en, required this.tags, this.hi});

  /// English summary, never empty.
  final String en;

  /// Hindi summary, when there is one.
  final String? hi;

  /// Suggested topic tags, not yet normalised.
  final List<String> tags;
}

/// Writes summaries. Implemented by the `metadata` package.
abstract interface class LinkSummarizer {
  /// Never throws. [Offline] when trying later may help (no network, busy,
  /// daily limit), [InvalidInput] when the page has too little text to ever
  /// summarise, [Unknown] for anything else.
  Future<Result<LinkSummary>> summarize(Bookmark bookmark);
}
