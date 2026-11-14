import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:core/core.dart';

/// Undo for [DeleteBookmark]: re-creates the bookmark exactly as it was.
class RestoreBookmark {
  /// Creates the use case.
  RestoreBookmark(this._repository);

  final BookmarkRepository _repository;

  /// Restores [b].
  Future<Result<void>> call(Bookmark b) => _repository.restore(b);
}
