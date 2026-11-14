import 'dart:convert';

import 'package:auth/auth.dart';

/// DEV-ONLY [GoogleSignInGateway] for the Firebase Auth emulator.
///
/// Real Google sign-in needs a real Firebase project. The Auth emulator
/// accepts an unsigned JSON "ID token" for the `google.com` provider, so this
/// lets the unchanged production sign-in path (`signInWithCredential`) work
/// locally. It is only wired in when `USE_EMULATOR=true`; a real backend
/// would reject the token.
class EmulatorGoogleSignInGateway implements GoogleSignInGateway {
  /// Signs in as [email] (the same email always maps to the same uid).
  EmulatorGoogleSignInGateway({this.email = 'dev@bookmark.test'});

  /// The fake Google account's email.
  final String email;

  @override
  Future<String> authenticate() async => jsonEncode({
    'sub': 'dev-user-$email',
    'email': email,
    'email_verified': true,
    'name': 'Dev User',
  });

  @override
  Future<void> signOut() async {}
}
