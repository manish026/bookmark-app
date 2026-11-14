import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _MockFirestore extends Mock implements FirebaseFirestore {}

void main() {
  late _MockFirestore fs;

  setUpAll(() => registerFallbackValue(const Settings()));

  setUp(() {
    fs = _MockFirestore();
    when(() => fs.settings = any()).thenReturn(const Settings());
  });

  Settings captured() =>
      verify(() => fs.settings = captureAny()).captured.single as Settings;

  test('native enables unlimited persistent cache', () {
    FirestoreBootstrap.configure(fs, isWeb: false);
    final s = captured();
    expect(s.persistenceEnabled, isTrue);
    expect(s.cacheSizeBytes, Settings.CACHE_SIZE_UNLIMITED);
    verifyNever(() => fs.useFirestoreEmulator(any(), any()));
  });

  test('web uses conservative settings without persistence', () {
    FirestoreBootstrap.configure(fs, isWeb: true);
    final s = captured();
    expect(s.persistenceEnabled, isFalse);
    expect(s.webExperimentalAutoDetectLongPolling, isTrue);
  });

  test('points at the emulator when host and port are given', () {
    FirestoreBootstrap.configure(
      fs,
      isWeb: false,
      emulatorHost: 'localhost',
      emulatorPort: 8080,
    );
    verify(() => fs.useFirestoreEmulator('localhost', 8080)).called(1);
    captured();
  });

  group('clearLocalCache', () {
    test('terminates, then clears persistence', () async {
      when(() => fs.terminate()).thenAnswer((_) async {});
      when(() => fs.clearPersistence()).thenAnswer((_) async {});

      await FirestoreBootstrap.clearLocalCache(fs, isWeb: false);

      verifyInOrder([() => fs.terminate(), () => fs.clearPersistence()]);
    });

    test('tolerates a failing terminate and still clears', () async {
      when(() => fs.terminate()).thenThrow(StateError('boom'));
      when(() => fs.clearPersistence()).thenAnswer((_) async {});

      await FirestoreBootstrap.clearLocalCache(fs, isWeb: false);

      verify(() => fs.clearPersistence()).called(1);
    });

    test('tolerates a failing clearPersistence', () async {
      when(() => fs.terminate()).thenAnswer((_) async {});
      when(() => fs.clearPersistence()).thenAnswer((_) async {
        throw StateError('boom');
      });

      await expectLater(
        FirestoreBootstrap.clearLocalCache(fs, isWeb: false, log: (_) {}),
        completes,
      );
    });

    test('a failed clear is logged and retried once after terminating '
        'again (something restarted the instance in between)', () async {
      final logs = <String>[];
      var clears = 0;
      when(() => fs.terminate()).thenAnswer((_) async {});
      when(() => fs.clearPersistence()).thenAnswer((_) async {
        if (clears++ == 0) throw StateError('instance restarted');
      });

      await FirestoreBootstrap.clearLocalCache(fs, isWeb: false, log: logs.add);

      verifyInOrder([
        () => fs.terminate(),
        () => fs.clearPersistence(),
        () => fs.terminate(),
        () => fs.clearPersistence(),
      ]);
      expect(clears, 2);
      expect(logs, hasLength(1));
      expect(logs.single, contains('instance restarted'));
    });

    test(
      'a clear that fails twice is logged twice and not retried again',
      () async {
        final logs = <String>[];
        when(() => fs.terminate()).thenAnswer((_) async {});
        when(() => fs.clearPersistence()).thenAnswer((_) async {
          throw StateError('boom');
        });

        await FirestoreBootstrap.clearLocalCache(
          fs,
          isWeb: false,
          log: logs.add,
        );

        verify(() => fs.clearPersistence()).called(2);
        expect(logs, hasLength(2));
      },
    );

    test('leaves the web instance alone (memory-only, not reusable)', () async {
      await FirestoreBootstrap.clearLocalCache(fs, isWeb: true);

      verifyNever(() => fs.terminate());
      verifyNever(() => fs.clearPersistence());
    });
  });
}
