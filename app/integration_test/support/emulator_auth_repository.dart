import 'dart:async';

import 'package:core/core.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// TEST-ONLY [AuthRepository] over the Firebase Auth emulator.
///
/// Google sign-in cannot be automated, so "Continue with Google" signs in
/// with the email/password account set in [nextSignIn]. Everything else is
/// the real FirebaseAuth instance (pointed at the emulator), so Firestore
/// sees a real emulator ID token and the security rules apply.
class EmulatorAuthRepository implements AuthRepository {
  /// Starts listening to [auth] state changes.
  EmulatorAuthRepository(this._auth) {
    _subscription = _auth.authStateChanges().listen(
      (user) => _emit(
        user == null
            ? const SignedOut()
            : SignedIn(
                AuthUser(
                  uid: user.uid,
                  email: user.email,
                  displayName: user.displayName,
                ),
              ),
      ),
      onError: (Object _) => _emit(const SignedOut()),
    );
  }

  final FirebaseAuth _auth;
  final StreamController<AuthState> _changes =
      StreamController<AuthState>.broadcast();
  late final StreamSubscription<User?> _subscription;
  AuthState _state = const AuthUnknown();

  /// Credentials the next "Continue with Google" tap signs in with. Null
  /// behaves like the user backing out.
  ({String email, String password})? nextSignIn;

  void _emit(AuthState state) {
    _state = state;
    _changes.add(state);
  }

  @override
  AuthState get currentState => _state;

  @override
  Stream<AuthState> watchAuthState() {
    // Closed when the consumer cancels.
    // ignore: close_sinks
    late final StreamController<AuthState> controller;
    StreamSubscription<AuthState>? forwarding;
    controller = StreamController<AuthState>(
      onListen: () {
        controller.add(_state);
        forwarding = _changes.stream.listen(controller.add);
      },
      onCancel: () => forwarding?.cancel(),
    );
    return controller.stream;
  }

  @override
  Future<Result<AuthUser>> signInWithGoogle() async {
    final credentials = nextSignIn;
    if (credentials == null) {
      return const Result.err(Cancelled('No test account configured'));
    }
    try {
      final result = await _auth.signInWithEmailAndPassword(
        email: credentials.email,
        password: credentials.password,
      );
      final user = result.user!;
      return Result.ok(AuthUser(uid: user.uid, email: user.email));
    } on FirebaseAuthException catch (e) {
      return Result.err(Unknown('Emulator sign-in failed (${e.code})'));
    }
  }

  @override
  Future<Result<void>> signOut() async {
    try {
      await _auth.signOut();
      return const Result.ok(null);
    } on FirebaseAuthException catch (e) {
      return Result.err(Unknown('Emulator sign-out failed (${e.code})'));
    }
  }

  /// The signed-in user's emulator ID token.
  Future<String> idToken() async {
    final token = await _auth.currentUser?.getIdToken();
    if (token == null) throw StateError('Nobody is signed in');
    return token;
  }

  /// Stops listening.
  Future<void> dispose() async {
    await _subscription.cancel();
    await _changes.close();
  }
}
