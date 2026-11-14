import 'dart:async';

import 'package:metadata/src/url_safety.dart';

/// Resolves a host name to its IP addresses, as printed by
/// `InternetAddress.address`. Injectable so tests never touch DNS.
typedef HostResolver = Future<List<String>> Function(String host);

/// Thrown when a host is, or resolves to, a non-public address.
final class BlockedHostException implements Exception {
  /// Creates a [BlockedHostException].
  const BlockedHostException(this.message);

  /// Why the host was refused.
  final String message;

  @override
  String toString() => 'BlockedHostException: $message';
}

/// Resolves [host] through [resolver] and returns its addresses only when
/// every one of them is public. A name with any private, loopback, link-local,
/// unique-local, multicast or reserved answer is refused outright, so a
/// mixed DNS answer cannot smuggle a local address in. IP literals are
/// checked without a lookup. Throws [BlockedHostException], or whatever the
/// resolver throws (including [TimeoutException] after [timeout]).
Future<List<String>> resolvePublic(
  String host,
  HostResolver resolver, {
  Duration timeout = const Duration(seconds: 3),
}) async {
  var name = host.toLowerCase();
  if (name.endsWith('.')) name = name.substring(0, name.length - 1);
  if (isIpLiteral(name)) {
    if (!isPublicAddress(name)) {
      throw BlockedHostException('$host is not a public address');
    }
    return [name];
  }
  final answers = await resolver(name).timeout(timeout);
  if (answers.isEmpty) throw BlockedHostException('$host did not resolve');
  for (final address in answers) {
    if (!isPublicAddress(address)) {
      throw BlockedHostException('$host resolves to non-public $address');
    }
  }
  return answers;
}
