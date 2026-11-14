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
  if (isIpLiteral(host)) return isPublicAddress(host);
  return true;
}

/// Whether [host] is an IP literal (IPv6, or any numeric/shorthand IPv4 form
/// a resolver would accept) rather than a name.
bool isIpLiteral(String host) =>
    host.contains(':') || _numericHost.hasMatch(host);

/// Whether [address] (an IPv4 or IPv6 literal, as printed by
/// `InternetAddress.address`) is a public, globally routable unicast address.
/// Anything unparsable is not public.
bool isPublicAddress(String address) =>
    address.contains(':') ? _isPublicIPv6(address) : _isPublicIPv4(address);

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
  final c = o[2];
  if (a == 0 || a == 10 || a == 127) return false;
  if (a >= 224) return false; // multicast 224/4, reserved 240/4, broadcast
  if (a == 169 && b == 254) return false;
  if (a == 172 && b >= 16 && b <= 31) return false;
  if (a == 192 && b == 168) return false;
  if (a == 100 && b >= 64 && b <= 127) return false; // CGNAT 100.64/10
  if (a == 192 && b == 0 && c == 0) return false; // IETF protocol 192.0.0/24
  if (a == 192 && b == 0 && c == 2) return false; // TEST-NET-1
  if (a == 198 && (b == 18 || b == 19)) return false; // benchmarking 198.18/15
  if (a == 198 && b == 51 && c == 100) return false; // TEST-NET-2
  if (a == 203 && b == 0 && c == 113) return false; // TEST-NET-3
  return true;
}

bool _isPublicIPv6(String host) {
  final List<int> bytes;
  try {
    bytes = Uri.parseIPv6Address(host);
  } on FormatException {
    return false;
  }
  bool zeros(int from, int to) => bytes.sublist(from, to).every((b) => b == 0);
  if (zeros(0, 15) && bytes[15] <= 1) return false; // :: and ::1
  if (zeros(0, 12)) return false; // ::/96 IPv4-compatible (deprecated)
  if (bytes[0] & 0xfe == 0xfc) return false; // fc00::/7 unique local
  if (bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80) return false; // fe80::/10
  if (bytes[0] == 0xff) return false; // ff00::/8 multicast
  if (bytes[0] == 0x20 && bytes[1] == 0x01) {
    // 2001::/32 Teredo and 2001:db8::/32 documentation.
    if (bytes[2] == 0 && bytes[3] == 0) return false;
    if (bytes[2] == 0x0d && bytes[3] == 0xb8) return false;
  }
  if (bytes[0] == 0x20 && bytes[1] == 0x02) {
    return _isPublicV4Bytes(bytes.sublist(2, 6)); // 6to4 2002::/16
  }
  if (bytes[0] == 0x00 &&
      bytes[1] == 0x64 &&
      bytes[2] == 0xff &&
      bytes[3] == 0x9b) {
    if (bytes[4] == 0 && zeros(4, 12)) {
      return _isPublicV4Bytes(bytes.sublist(12)); // NAT64 64:ff9b::/96
    }
    return false; // 64:ff9b:1::/48 local-use NAT64
  }
  final mapped = zeros(0, 10) && bytes[10] == 0xff && bytes[11] == 0xff;
  if (mapped) return _isPublicV4Bytes(bytes.sublist(12)); // ::ffff:a.b.c.d
  return true;
}
