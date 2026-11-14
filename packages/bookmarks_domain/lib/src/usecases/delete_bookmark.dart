import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:core/core.dart';

/// Deletes a bookmark by id.
class DeleteBookmark {
  /// Creates the use case.
  DeleteBookmark(this._repository);

  final BookmarkRepository _repository;

  /// Deleting a missing id succeeds.
  Future<Result<void>> call(String id) => _repository.delete(id);
}
