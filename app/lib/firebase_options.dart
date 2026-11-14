// Firebase options built from --dart-define values.
//
// Defaults target the local emulator project `demo-bookmark`, which needs no
// real Firebase project. This file can be replaced wholesale by
// `flutterfire configure` output; see app/README.md.

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// [FirebaseOptions] for the running platform.
abstract final class AppFirebaseOptions {
  // Fake but well-formed ("AIza" + 35 chars): the iOS/macOS SDK aborts at
  // Firebase.initializeApp on a malformed key, and the emulators accept any.
  static const _apiKey = String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: 'AIzaSyDemoKeyDemoKeyDemoKeyDemoKey00000',
  );
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _senderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
    defaultValue: '000000000000',
  );
  static const _projectId = String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'demo-bookmark',
  );
  static const _authDomain = String.fromEnvironment(
    'FIREBASE_AUTH_DOMAIN',
    defaultValue: '$_projectId.firebaseapp.com',
  );
  static const _storageBucket = String.fromEnvironment(
    'FIREBASE_STORAGE_BUCKET',
    defaultValue: '$_projectId.appspot.com',
  );
  static const _iosBundleId = String.fromEnvironment(
    'FIREBASE_IOS_BUNDLE_ID',
    defaultValue: 'dev.bookmarkinbox.app',
  );

  /// Options for the current platform.
  static FirebaseOptions get current =>
      forPlatform(defaultTargetPlatform, isWeb: kIsWeb);

  /// Options for [platform]; [isWeb] wins over [platform].
  static FirebaseOptions forPlatform(
    TargetPlatform platform, {
    bool isWeb = false,
  }) {
    final kind = isWeb
        ? 'web'
        : switch (platform) {
            TargetPlatform.iOS || TargetPlatform.macOS => 'ios',
            _ => 'android',
          };
    final apple = kind == 'ios';
    return FirebaseOptions(
      apiKey: _apiKey,
      appId: _appId.isNotEmpty ? _appId : '1:$_senderId:$kind:0000000000000000',
      messagingSenderId: _senderId,
      projectId: _projectId,
      authDomain: isWeb ? _authDomain : null,
      storageBucket: _storageBucket,
      iosBundleId: apple ? _iosBundleId : null,
    );
  }
}
