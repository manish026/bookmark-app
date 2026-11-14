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

  /// Longest accepted URL, matching the Firestore rules cap on `url` and
  /// `normalizedUrl`. Counted in UTF-16 code units (Dart `String.length`,
  /// Swift `utf16.count`), which is never fewer than the Unicode code points
  /// the rules' `size()` may count, so this check is never looser than the
  /// rules. The normalised URL is pure ASCII, so for it every unit agrees.
  static const maxLength = 2048;

  /// Returns the normalised URL string or an [InvalidUrl] failure.
  ///
  /// Rules: trim; the trimmed input must be at most [maxLength] UTF-16 code
  /// units; scheme must be http or https (ASCII case-insensitive) followed
  /// by `://`; userinfo, IPv6 literals and authorities with more than one `:` are
  /// rejected; host lowercased
  /// ASCII-only (`A`-`Z` only, and never inside an existing `%XX` escape);
  /// empty path becomes `/`; default ports (80 for http, 443 for https)
  /// removed; fragment removed; `utm_*` and [trackingParams] removed (key
  /// compared ASCII case-insensitively); remaining query segments sorted by
  /// key, ties by whole segment, empty segments dropped; all
  /// trailing slashes on the path are removed unless the path is just `/`;
  /// characters below 0x21 and above 0x7E in host, path and query are
  /// percent-encoded as UTF-8 with uppercase hex; existing `%XX` escapes are
  /// kept verbatim (never decoded or re-cased). The result is ASCII-only and
  /// is rejected when longer than [maxLength]. Delimiters (`:/?#&=@`) are
  /// matched as single code points, so a following combining mark never
  /// hides one (the Swift mirror works on Unicode scalars for the same
  /// reason).
  static Result<String> normalize(String raw) {
    const invalid = Err<String>(InvalidUrl('Not a valid http(s) URL'));
    final input = raw.trim();
    if (input.length > maxLength) return invalid;
    final schemeEnd = input.indexOf('://');
    if (schemeEnd <= 0) return invalid;
    final scheme = _asciiLower(input.substring(0, schemeEnd));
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
    if (colon != authority.indexOf(':')) return invalid;
    if (colon >= 0) {
      host = authority.substring(0, colon);
      final portText = authority.substring(colon + 1);
      if (portText.isNotEmpty) {
        if (!RegExp(r'^\d{1,5}$').hasMatch(portText)) return invalid;
        port = int.parse(portText);
        if (port < 1 || port > 65535) return invalid;
      }
    }
    if (host.isEmpty || host.contains(RegExp(r'[\s\x00-\x1f\x7f\x85\\]'))) {
      return invalid;
    }
    host = _encode(_lowerHost(host));
    if (port == (scheme == 'https' ? 443 : 80)) port = null;

    while (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }

    final segments = <(String, String)>[];
    for (final segment in query.split('&')) {
      if (segment.isEmpty) continue;
      final eq = segment.indexOf('=');
      final key = eq < 0 ? segment : segment.substring(0, eq);
      final lowerKey = _asciiLower(key);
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
    final normalized = out.toString();
    if (normalized.length > maxLength) return invalid;
    return Result.ok(normalized);
  }

  static bool _isUpper(int c) => c >= 0x41 && c <= 0x5a;

  static bool _isHex(int c) =>
      (c >= 0x30 && c <= 0x39) ||
      (c >= 0x41 && c <= 0x46) ||
      (c >= 0x61 && c <= 0x66);

  static String _asciiLower(String s) =>
      String.fromCharCodes(s.codeUnits.map((c) => _isUpper(c) ? c + 0x20 : c));

  /// ASCII-lowercases [host] but copies `%XX` escapes verbatim, so an
  /// encoded non-ASCII host stays stable when normalised again.
  static String _lowerHost(String host) {
    final units = host.codeUnits;
    final out = StringBuffer();
    var i = 0;
    while (i < units.length) {
      final c = units[i];
      if (c == 0x25 &&
          i + 2 < units.length &&
          _isHex(units[i + 1]) &&
          _isHex(units[i + 2])) {
        out.writeCharCode(c);
        out.writeCharCode(units[i + 1]);
        out.writeCharCode(units[i + 2]);
        i += 3;
        continue;
      }
      out.writeCharCode(_isUpper(c) ? c + 0x20 : c);
      i++;
    }
    return out.toString();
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
