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
}
