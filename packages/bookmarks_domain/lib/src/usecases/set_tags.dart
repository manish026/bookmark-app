import 'package:bookmarks_domain/src/bookmark_repository.dart';
import 'package:bookmarks_domain/src/tag_normalizer.dart';
import 'package:core/core.dart';

/// Replaces a bookmark's tags with the normalised form of [call]'s input.
class SetTags {
  /// Creates the use case.
  SetTags(this._repository);

  final BookmarkRepository _repository;

  /// Stores [TagNormalizer.normalizeAll] of [rawTags]: invalid tags are
  /// dropped, duplicates removed, at most 20 kept; an empty result clears
  /// the tags. [NotFound] if [id] does not exist.
  Future<Result<void>> call(String id, List<String> rawTags) =>
      _repository.setTags(id, TagNormalizer.normalizeAll(rawTags));
}
