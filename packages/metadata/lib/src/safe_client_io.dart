import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:metadata/src/host_check.dart';

/// Resolves [host] with the system resolver.
Future<List<String>> systemResolve(String host) async {
  final addresses = await InternetAddress.lookup(host);
  return [for (final a in addresses) a.address];
}

/// An [http.Client] that cannot be talked into local-network requests by DNS.
///
/// Every new connection resolves the host through [resolver], refuses it
/// unless all answers are public, and then connects to that verified address
/// itself. The connection is never re-resolved, so DNS rebinding between a
/// check and the connect is impossible; TLS still validates the certificate
/// against (and sends SNI for) the original host name, and the `Host` header
/// is untouched. System proxies are disabled so the check cannot be skipped.
http.Client createSafeHttpClient({
  HostResolver resolver = systemResolve,
  Duration resolveTimeout = const Duration(seconds: 3),
}) {
  final inner = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionFactory = (url, proxyHost, proxyPort) async {
      final addresses = await resolvePublic(
        url.host,
        resolver,
        timeout: resolveTimeout,
      );
      final parsed = [for (final a in addresses) InternetAddress(a)]
        ..sort(
          (a, b) => a.type == b.type
              ? 0
              : (a.type == InternetAddressType.IPv4 ? -1 : 1),
        );
      final task = await Socket.startConnect(parsed.first, url.port);
      if (url.scheme != 'https') return task;
      // A custom factory must hand back an already secure socket for https.
      // Securing over the connected socket with the URL's host name makes
      // TLS send SNI and verify the certificate for the name, not the IP.
      return ConnectionTask.fromSocket(
        task.socket.then(
          (socket) => SecureSocket.secure(socket, host: url.host),
        ),
        task.cancel,
      );
    };
  return IOClient(inner);
}
