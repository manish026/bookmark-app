import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/link_summary.dart';
import 'package:bookmarks_domain/src/tag_normalizer.dart';
import 'package:core/core.dart';

/// Writes the summary of one bookmark when the user asks for it, and stores
/// it so it is only ever made once.
class SummarizeBookmark {
  /// Creates the use case.
  SummarizeBookmark({
    required BookmarkRepository repository,
    required LinkSummarizer summarizer,
  }) : _repository = repository,
       _summarizer = summarizer;

  final BookmarkRepository _repository;
  final LinkSummarizer _summarizer;
  final _running = <String, Future<Result<LinkSummary>>>{};

  /// The stored summary of [bookmark], or a new one. Asking again while one is
  /// being written waits for it. Suggested tags are stored only if the
  /// bookmark has none. A summary that could not be stored is still returned.
  Future<Result<LinkSummary>> call(Bookmark bookmark) {
    final en = bookmark.summary;
    if (en != null) {
      return Future.value(
        Result.ok(
          LinkSummary(en: en, hi: bookmark.summaryHi, tags: bookmark.tags),
        ),
      );
    }
    return _running[bookmark.id] ??= _write(bookmark).whenComplete(() {
      // A block, not an arrow: returning the removed future would make this
      // one wait for itself.
      _running.remove(bookmark.id);
    });
  }

  Future<Result<LinkSummary>> _write(Bookmark bookmark) async {
    final result = await _summarizer.summarize(bookmark);
    final summary = result.valueOrNull;
    if (summary != null) {
      await _repository.applySummary(
        id: bookmark.id,
        patch: SummaryPatch(
          summary: summary.en,
          summaryHi: summary.hi,
          tags: TagNormalizer.normalizeAll(summary.tags),
        ),
      );
    }
    return result;
  }
}
