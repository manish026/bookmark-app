import 'package:auth/src/firebase_auth_gateway.dart';
import 'package:flutter/foundation.dart';

/// Shares the Firebase Auth session with the iOS/macOS Share Extension via a
/// keychain access group. No-op on every other platform.
///
/// Call after `Firebase.initializeApp` and before the first auth event is
/// consumed. [accessGroup] is `<TeamID>.<group>` and must match the keychain
/// sharing entitlement of both the app and the extension.
///
/// [gateway], [platform] and [isWeb] exist for tests.
Future<void> configureSharedKeychain(
  String accessGroup, {
  FirebaseAuthGateway? gateway,
  TargetPlatform? platform,
  bool isWeb = kIsWeb,
}) async {
  if (isWeb) return;
  switch (platform ?? defaultTargetPlatform) {
    case TargetPlatform.iOS:
    case TargetPlatform.macOS:
      await (gateway ?? DefaultFirebaseAuthGateway()).useUserAccessGroup(
        accessGroup,
      );
    case TargetPlatform.android:
    case TargetPlatform.fuchsia:
    case TargetPlatform.linux:
    case TargetPlatform.windows:
      return;
  }
}
