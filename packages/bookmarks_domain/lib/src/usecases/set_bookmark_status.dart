import 'package:bookmarks_domain/src/bookmark.dart';
import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:core/core.dart';

/// Changes the reading state: archive with [BookmarkStatus.archived],
/// restore from the archive with [BookmarkStatus.unread].
class SetBookmarkStatus {
  /// Creates the use case.
  SetBookmarkStatus(this._repository);

  final BookmarkRepository _repository;

  /// [NotFound] if [id] does not exist.
  Future<Result<void>> call(String id, BookmarkStatus status) =>
      _repository.setStatus(id, status);
}
