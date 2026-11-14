import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:metadata/src/safe_getter.dart';

/// One way of learning about a URL. Strategies are tried in order; one that
/// does not apply, fails or finds nothing lets the next one run.
abstract interface class MetadataStrategy {
  /// Whether this strategy knows how to handle [url].
  bool appliesTo(Uri url);

  /// Returns metadata, or null when nothing useful was found.
  Future<Metadata?> fetch(Uri url, SafeGetter getter);
}
