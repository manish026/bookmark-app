import 'package:core/core.dart';

/// What we learn about a page.
final class Metadata {
  /// Creates [Metadata].
  const Metadata({this.title, this.description, this.imageUrl, this.siteName});

  /// Page title.
  final String? title;

  /// Page description.
  final String? description;

  /// Absolute preview image URL.
  final String? imageUrl;

  /// Site name.
  final String? siteName;

  /// True when nothing useful was found.
  bool get isEmpty =>
      title == null &&
      description == null &&
      imageUrl == null &&
      siteName == null;

  @override
  bool operator ==(Object other) =>
      other is Metadata &&
      other.title == title &&
      other.description == description &&
      other.imageUrl == imageUrl &&
      other.siteName == siteName;

  @override
  int get hashCode => Object.hash(title, description, imageUrl, siteName);
}

/// Fetches metadata for a URL. Implemented by the `metadata` package.
abstract interface class MetadataFetcher {
  /// Never throws. [MetadataUnavailable] on timeout, block or no data.
  Future<Result<Metadata>> fetch(Uri url);
}
