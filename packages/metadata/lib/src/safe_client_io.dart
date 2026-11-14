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

/// Starts a TCP connection to a verified [address]; a test seam.
typedef SocketConnector = Future<ConnectionTask<Socket>> Function(
  InternetAddress address,
  int port,
);

Future<ConnectionTask<Socket>> _startConnect(
  InternetAddress address,
  int port,
) => Socket.startConnect(address, port);

/// An [http.Client] that cannot be talked into local-network requests by DNS.
///
/// Every new connection resolves the host through [resolver], refuses it
/// unless all answers are public, and then connects to that verified address
/// itself. The connection is never re-resolved, so DNS rebinding between a
/// check and the connect is impossible; TLS still validates the certificate
/// against (and sends SNI for) the original host name, and the `Host` header
/// is untouched. System proxies are disabled so the check cannot be skipped.
///
/// Each verified address is tried in order (IPv4 first); an attempt that
/// fails, or whose TCP connect plus TLS handshake exceeds [connectTimeout],
/// is cancelled before the next one starts.
http.Client createSafeHttpClient({
  HostResolver resolver = systemResolve,
  Duration resolveTimeout = const Duration(seconds: 3),
  Duration connectTimeout = const Duration(seconds: 5),
  SocketConnector connector = _startConnect,
}) {
  final inner = HttpClient()
    ..connectionTimeout = connectTimeout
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
      Object? lastError;
      for (final address in parsed) {
        try {
          return await _connect(address, url, connector, connectTimeout);
        } on Object catch (e) {
          lastError = e;
        }
      }
      throw lastError ?? const SocketException('No address to connect to');
    };
  return IOClient(inner);
}

/// One connect attempt to a verified [address], bounded by [timeout] for the
/// TCP connect and TLS handshake together; the attempt is cancelled on failure.
Future<ConnectionTask<Socket>> _connect(
  InternetAddress address,
  Uri url,
  SocketConnector connector,
  Duration timeout,
) async {
  final task = await connector(address, url.port);
  Socket? raw;
  final socketFuture = url.scheme == 'https'
      // A custom factory must hand back an already secure socket for https.
      // Securing over the connected socket with the URL's host name makes
      // TLS send SNI and verify the certificate for the name, not the IP.
      ? task.socket.then((socket) {
          raw = socket;
          return SecureSocket.secure(socket, host: url.host);
        })
      : task.socket;
  final socket = socketFuture.timeout(timeout);
  try {
    await socket;
  } on Object {
    task.cancel();
    raw?.destroy();
    rethrow;
  }
  return ConnectionTask.fromSocket(socket, task.cancel);
}
