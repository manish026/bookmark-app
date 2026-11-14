import 'dart:async';

import 'package:metadata/src/host_check.dart';
import 'package:test/test.dart';

void main() {
  Future<List<String>> answering(List<String> addresses, [String? expected]) =>
      Future.value(addresses);

  test('a name that resolves privately is refused', () {
    expect(
      resolvePublic('127.0.0.1.nip.io', (_) => answering(['127.0.0.1'])),
      throwsA(isA<BlockedHostException>()),
    );
  });

  test('one private answer among public ones refuses the name', () {
    expect(
      resolvePublic(
        'mixed.example.com',
        (_) => answering(['93.184.216.34', '10.0.0.5']),
      ),
      throwsA(isA<BlockedHostException>()),
    );
  });

  test('an IPv6 private answer refuses the name', () {
    expect(
      resolvePublic(
        'v6.example.com',
        (_) => answering(['93.184.216.34', 'fd00::1']),
      ),
      throwsA(isA<BlockedHostException>()),
    );
  });

  test('an empty answer is refused', () {
    expect(
      resolvePublic('none.example.com', (_) => answering([])),
      throwsA(isA<BlockedHostException>()),
    );
  });

  test('all-public answers pass and are returned', () async {
    expect(
      await resolvePublic(
        'ok.example.com',
        (_) => answering(['93.184.216.34', '2606:4700::1111']),
      ),
      ['93.184.216.34', '2606:4700::1111'],
    );
  });

  test('literals are checked without a lookup', () async {
    var lookups = 0;
    Future<List<String>> counting(String _) {
      lookups++;
      return answering(['93.184.216.34']);
    }

    expect(await resolvePublic('8.8.8.8', counting), ['8.8.8.8']);
    await expectLater(
      resolvePublic('192.168.0.1', counting),
      throwsA(isA<BlockedHostException>()),
    );
    expect(lookups, 0);
  });

  test('a resolver that hangs times out', () {
    expect(
      resolvePublic(
        'slow.example.com',
        (_) => Completer<List<String>>().future,
        timeout: const Duration(milliseconds: 50),
      ),
      throwsA(isA<TimeoutException>()),
    );
  });
}
