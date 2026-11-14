import 'package:google_sign_in/google_sign_in.dart';

/// The slice of `GoogleSignIn` the repository needs.
abstract interface class GoogleSignInGateway {
  /// Runs the interactive Google sign-in and returns the Google ID token.
  ///
  /// Throws [GoogleSignInException] (code `canceled` when the user backs out).
  Future<String> authenticate();

  /// Signs out of Google.
  Future<void> signOut();
}

/// [GoogleSignInGateway] backed by `GoogleSignIn.instance` (v7 API).
///
/// `GoogleSignIn.initialize` must run exactly once before any other call, so
/// it is done lazily on first use.
class DefaultGoogleSignInGateway implements GoogleSignInGateway {
  /// Creates a gateway. [clientId] and [serverClientId] override the values
  /// from the platform configuration files; see the package README.
  DefaultGoogleSignInGateway({
    this.clientId,
    this.serverClientId,
    GoogleSignIn? googleSignIn,
  }) : _googleSignIn = googleSignIn;

  /// OAuth client id; required on iOS/macOS if not in `GoogleService-Info.plist`.
  final String? clientId;

  /// Web (server) OAuth client id; required on Android.
  final String? serverClientId;

  final GoogleSignIn? _googleSignIn;
  Future<void>? _initialized;

  GoogleSignIn get _google => _googleSignIn ?? GoogleSignIn.instance;

  Future<void> _ensureInitialized() => _initialized ??= _google.initialize(
    clientId: clientId,
    serverClientId: serverClientId,
  );

  @override
  Future<String> authenticate() async {
    await _ensureInitialized();
    final account = await _google.authenticate();
    final idToken = account.authentication.idToken;
    if (idToken == null) {
      throw StateError('Google Sign-In returned no ID token');
    }
    return idToken;
  }

  @override
  Future<void> signOut() async {
    await _ensureInitialized();
    await _google.signOut();
  }
}
