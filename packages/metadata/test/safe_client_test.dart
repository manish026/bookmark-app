@TestOn('vm')
library;

import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:metadata/metadata.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer server;
  late int connections;

  setUp(() async {
    connections = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      connections++;
      request.response
        ..write('secret')
        ..close();
    });
  });
  tearDown(() => server.close(force: true));

  test('a public-looking name resolving to loopback never connects', () async {
    final client = createSafeHttpClient(resolver: (_) async => ['127.0.0.1']);
    addTearDown(client.close);
    await expectLater(
      client.get(Uri.parse('http://evil.example.com:${server.port}/')),
      throwsA(anything),
    );
    expect(connections, 0);
  });

  test('a mixed answer including loopback never connects', () async {
    final client = createSafeHttpClient(
      resolver: (_) async => ['93.184.216.34', '127.0.0.1'],
    );
    addTearDown(client.close);
    await expectLater(
      client.get(Uri.parse('http://mixed.example.com:${server.port}/')),
      throwsA(anything),
    );
    expect(connections, 0);
  });

  test('a literal loopback URL never connects', () async {
    final client = createSafeHttpClient();
    addTearDown(client.close);
    await expectLater(
      client.get(Uri.parse('http://127.0.0.1:${server.port}/')),
      throwsA(anything),
    );
    expect(connections, 0);
  });

  test('is a plain http.Client', () {
    final http.Client client = createSafeHttpClient();
    client.close();
  });
}
