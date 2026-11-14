import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:core/core.dart';

/// Marks or unmarks a bookmark as a favourite.
class SetFavorite {
  /// Creates the use case.
  SetFavorite(this._repository);

  final BookmarkRepository _repository;

  /// [NotFound] if [id] does not exist.
  Future<Result<void>> call(String id, bool value) =>
      _repository.setFavorite(id, value);
}
