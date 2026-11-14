/// Whether [url] may be fetched: http(s) only, and never a loopback, private,
/// link-local or otherwise local-network host.
bool isSafeUrl(Uri url) {
  if (url.scheme != 'http' && url.scheme != 'https') return false;
  var host = url.host.toLowerCase();
  if (host.endsWith('.')) host = host.substring(0, host.length - 1);
  if (host.isEmpty) return false;
  if (host == 'localhost' ||
      host.endsWith('.localhost') ||
      host.endsWith('.local')) {
    return false;
  }
  if (host.contains(':')) return _isPublicIPv6(host);
  if (_numericHost.hasMatch(host)) return _isPublicIPv4(host);
  return true;
}

/// Hosts made only of decimal/hex numbers. Resolvers accept shorthand such as
/// `2130706433` or `0x7f.1` for IPv4 addresses, so anything that is not a
/// canonical dotted quad is rejected.
final RegExp _numericHost = RegExp(
  r'^(0x[0-9a-f]+|\d+)(\.(0x[0-9a-f]+|\d+))*$',
  caseSensitive: false,
);

final RegExp _dottedQuad = RegExp(r'^(0|[1-9]\d{0,2})(\.(0|[1-9]\d{0,2})){3}$');

bool _isPublicIPv4(String host) {
  if (!_dottedQuad.hasMatch(host)) return false;
  final octets = host.split('.').map(int.parse).toList();
  if (octets.any((o) => o > 255)) return false;
  return _isPublicV4Bytes(octets);
}

bool _isPublicV4Bytes(List<int> o) {
  final a = o[0];
  final b = o[1];
  if (a == 0 || a == 10 || a == 127) return false;
  if (a == 169 && b == 254) return false;
  if (a == 172 && b >= 16 && b <= 31) return false;
  if (a == 192 && b == 168) return false;
  if (a == 100 && b >= 64 && b <= 127) return false;
  return true;
}

bool _isPublicIPv6(String host) {
  final List<int> bytes;
  try {
    bytes = Uri.parseIPv6Address(host);
  } on FormatException {
    return false;
  }
  if (bytes.every((b) => b == 0)) return false; // ::
  if (bytes.sublist(0, 15).every((b) => b == 0) && bytes[15] == 1) {
    return false; // ::1
  }
  if (bytes[0] & 0xfe == 0xfc) return false; // fc00::/7
  if (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80) return false; // fe80::/10
  final mapped =
      bytes.sublist(0, 10).every((b) => b == 0) &&
      bytes[10] == 0xff &&
      bytes[11] == 0xff; // ::ffff:a.b.c.d
  if (mapped) return _isPublicV4Bytes(bytes.sublist(12));
  return true;
}
