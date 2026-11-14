import 'package:bookmark_app/config/app_config.dart';
import 'package:bookmark_app/firebase_options.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('environment defaults target nothing real', () {
    const config = AppConfig.fromEnvironment();

    expect(config.useEmulator, isFalse);
    expect(config.emulatorHost, 'localhost');
    expect(config.authEmulatorPort, 9099);
    expect(config.firestoreEmulatorPort, 8080);
    expect(config.googleClientId, isNull);
    expect(config.googleServerClientId, isNull);
    expect(config.keychainGroup, isNull);
  });

  test('Firebase options default to the demo emulator project', () {
    final options = AppFirebaseOptions.forPlatform(TargetPlatform.android);

    expect(options.projectId, 'demo-bookmark');
    expect(options.apiKey, 'AIzaSyDemoKeyDemoKeyDemoKeyDemoKey00000');
    expect(options.apiKey, hasLength(39), reason: 'iOS SDK key format');
    expect(options.apiKey, startsWith('AIza'));
    expect(options.appId, contains(':android:'));
    expect(
      AppFirebaseOptions.forPlatform(TargetPlatform.iOS).appId,
      contains(':ios:'),
    );
    expect(
      AppFirebaseOptions.forPlatform(TargetPlatform.android, isWeb: true).appId,
      contains(':web:'),
    );
    expect(AppFirebaseOptions.current.projectId, 'demo-bookmark');
  });
}
