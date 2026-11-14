import 'package:core/src/failure.dart';
import 'package:core/src/result.dart';

/// Normalises shared URLs so the same link always maps to the same bookmark.
///
/// The rules here are mirrored in Swift by the iOS/macOS share extensions.
/// `test/fixtures/url_normalization.json` is the shared source of truth.
abstract final class UrlNormalizer {
  /// Query parameters removed because they only track the share, not the page.
  static const trackingParams = <String>{
    'fbclid',
    'gclid',
    'igshid',
    'igsh',
    'mc_cid',
    'mc_eid',
    'ref',
    'ref_src',
    's',
    'si',
    'feature',
    'spm',
  };

  /// Returns the normalised URL string or an [InvalidUrl] failure.
  ///
  /// Rules: trim; scheme must be http or https; host lowercased; default
  /// ports removed; fragment removed; `utm_*` and [trackingParams] removed;
  /// remaining query params sorted by key; a lone trailing slash on the path
  /// is removed unless the path is just `/`.
  static Result<String> normalize(String raw) {
    throw UnimplementedError('Owned by the core package agent (TDD).');
  }
}
