import 'dart:convert';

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
  /// Rules: trim; scheme must be http or https (case-insensitive) followed
  /// by `://`; userinfo and IPv6 literals are rejected; host lowercased;
  /// empty path becomes `/`; default ports (80 for http, 443 for https)
  /// removed; fragment removed; `utm_*` and [trackingParams] removed (key
  /// compared case-insensitively); remaining query segments sorted by key,
  /// ties by whole segment, empty segments dropped; exactly one trailing
  /// slash on the path is removed unless the path is just `/`; characters
  /// below 0x21 and above 0x7E are percent-encoded as UTF-8 with uppercase
  /// hex; existing `%XX` escapes are kept verbatim (never decoded or
  /// re-cased).
  static Result<String> normalize(String raw) {
    const invalid = Err<String>(InvalidUrl('Not a valid http(s) URL'));
    final input = raw.trim();
    final schemeEnd = input.indexOf('://');
    if (schemeEnd <= 0) return invalid;
    final scheme = input.substring(0, schemeEnd).toLowerCase();
    if (scheme != 'http' && scheme != 'https') return invalid;

    var rest = input.substring(schemeEnd + 3);
    final hash = rest.indexOf('#');
    if (hash >= 0) rest = rest.substring(0, hash);

    var query = '';
    var beforeQuery = rest;
    final questionMark = rest.indexOf('?');
    if (questionMark >= 0) {
      beforeQuery = rest.substring(0, questionMark);
      query = rest.substring(questionMark + 1);
    }

    final slash = beforeQuery.indexOf('/');
    final authority = slash < 0 ? beforeQuery : beforeQuery.substring(0, slash);
    var path = slash < 0 ? '/' : beforeQuery.substring(slash);

    if (authority.contains(RegExp(r'[@\[\]]'))) return invalid;
    var host = authority;
    int? port;
    final colon = authority.lastIndexOf(':');
    if (colon >= 0) {
      host = authority.substring(0, colon);
      final portText = authority.substring(colon + 1);
      if (portText.isNotEmpty) {
        if (!RegExp(r'^\d{1,5}$').hasMatch(portText)) return invalid;
        port = int.parse(portText);
        if (port < 1 || port > 65535) return invalid;
      }
    }
    if (host.isEmpty || host.contains(RegExp(r'[\s\x00-\x1f\x7f\\]'))) {
      return invalid;
    }
    host = host.toLowerCase();
    if (port == (scheme == 'https' ? 443 : 80)) port = null;

    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    final segments = <(String, String)>[];
    for (final segment in query.split('&')) {
      if (segment.isEmpty) continue;
      final eq = segment.indexOf('=');
      final key = eq < 0 ? segment : segment.substring(0, eq);
      final lowerKey = key.toLowerCase();
      if (lowerKey.startsWith('utm_') || trackingParams.contains(lowerKey)) {
        continue;
      }
      segments.add((_encode(key), _encode(segment)));
    }
    segments.sort((a, b) {
      final byKey = a.$1.compareTo(b.$1);
      return byKey != 0 ? byKey : a.$2.compareTo(b.$2);
    });

    final out = StringBuffer('$scheme://$host');
    if (port != null) out.write(':$port');
    out.write(_encode(path));
    if (segments.isNotEmpty) {
      out
        ..write('?')
        ..write(segments.map((s) => s.$2).join('&'));
    }
    return Result.ok(out.toString());
  }

  static String _encode(String s) {
    final out = StringBuffer();
    for (final rune in s.runes) {
      if (rune <= 0x20 || rune >= 0x7f) {
        for (final byte in utf8.encode(String.fromCharCode(rune))) {
          out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
        }
      } else {
        out.writeCharCode(rune);
      }
    }
    return out.toString();
  }
}
