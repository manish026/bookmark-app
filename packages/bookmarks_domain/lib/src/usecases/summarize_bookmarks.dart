import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/link_summary.dart';
import 'package:bookmarks_domain/src/tag_normalizer.dart';
import 'package:core/core.dart';

/// Adds a summary and topic tags to bookmarks that have none.
class SummarizeBookmarks {
  /// Creates the use case.
  SummarizeBookmarks({
    required BookmarkRepository repository,
    required LinkSummarizer summarizer,
  }) : _repository = repository,
       _summarizer = summarizer;

  /// Failed tries after which a bookmark is left without a summary.
  static const maxAttempts = 3;

  /// Most bookmarks handled by one [call].
  static const batchSize = 5;

  final BookmarkRepository _repository;
  final LinkSummarizer _summarizer;

  /// Whether [b] is waiting for a summary: its details are loaded, it is not
  /// archived and tries are left.
  static bool needsSummary(Bookmark b) =>
      b.summary == null &&
      b.summaryAttempts < maxAttempts &&
      b.metadataStatus != MetadataStatus.pending &&
      b.status != BookmarkStatus.archived;

  /// Summarises the first [batchSize] of [bookmarks] that need it, one at a
  /// time. Stops at the first [Offline] without using up a try. Returns how
  /// many summaries were stored.
  Future<int> call(Iterable<Bookmark> bookmarks) async {
    var stored = 0;
    for (final b in bookmarks.where(needsSummary).take(batchSize).toList()) {
      final result = await _summarizer.summarize(b);
      final failure = result.failureOrNull;
      if (failure is Offline) break;
      final summary = result.valueOrNull;
      final applied = await _repository.applySummary(
        id: b.id,
        patch: SummaryPatch(
          attempts: failure is InvalidInput
              ? maxAttempts
              : b.summaryAttempts + 1,
          summary: summary?.en,
          summaryHi: summary?.hi,
          tags: TagNormalizer.normalizeAll(summary?.tags ?? const []),
        ),
      );
      if (summary != null && applied.isOk) stored++;
    }
    return stored;
  }
}
