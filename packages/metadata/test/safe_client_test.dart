@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:metadata/src/safe_client_io.dart';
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

  group('connecting', () {
    const publicA = '93.184.216.34';
    const publicB = '93.184.216.35';

    test(
      'falls back to the next verified address when a connect fails',
      () async {
        final tried = <String>[];
        final client = createSafeHttpClient(
          resolver: (_) async => [publicA, publicB],
          connector: (address, port) {
            tried.add(address.address);
            if (address.address == publicA) {
              return Future<ConnectionTask<Socket>>.error(
                const SocketException('refused'),
              );
            }
            return Socket.startConnect(
              InternetAddress.loopbackIPv4,
              server.port,
            );
          },
        );
        addTearDown(client.close);
        final response = await client.get(
          Uri.parse('http://two.example.com:${server.port}/'),
        );
        expect(response.body, 'secret');
        expect(tried, [publicA, publicB]);
      },
    );

    test('a connect that hangs is cancelled at the timeout, then the next '
        'address is tried', () async {
      var cancelled = 0;
      final client = createSafeHttpClient(
        resolver: (_) async => [publicA, publicB],
        connectTimeout: const Duration(milliseconds: 200),
        connector: (address, port) async {
          if (address.address == publicA) {
            return ConnectionTask.fromSocket(
              Completer<Socket>().future,
              () => cancelled++,
            );
          }
          return Socket.startConnect(InternetAddress.loopbackIPv4, server.port);
        },
      );
      addTearDown(client.close);
      final watch = Stopwatch()..start();
      final response = await client.get(
        Uri.parse('http://hang.example.com:${server.port}/'),
      );
      expect(response.body, 'secret');
      expect(cancelled, 1);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
    });

    test('when every verified address fails the request fails', () async {
      final tried = <String>[];
      final client = createSafeHttpClient(
        resolver: (_) async => [publicA, publicB],
        connectTimeout: const Duration(milliseconds: 100),
        connector: (address, port) {
          tried.add(address.address);
          return Future<ConnectionTask<Socket>>.error(
            const SocketException('refused'),
          );
        },
      );
      addTearDown(client.close);
      await expectLater(
        client.get(Uri.parse('http://none.example.com:${server.port}/')),
        throwsA(anything),
      );
      expect(tried, [publicA, publicB]);
      expect(connections, 0);
    });
  });

  test('is a plain http.Client', () {
    final http.Client client = createSafeHttpClient();
    client.close();
  });
}
