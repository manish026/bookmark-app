import 'dart:async';

import 'package:auth/src/firebase_auth_gateway.dart';
import 'package:auth/src/google_sign_in_gateway.dart';
import 'package:core/core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// [AuthRepository] backed by Firebase Auth and Google Sign-In.
///
/// Every public method returns values; nothing is thrown across the package
/// boundary.
class FirebaseAuthRepository implements AuthRepository {
  /// Creates the repository and starts listening to Firebase auth state.
  ///
  /// Defaults use the real Firebase and Google SDKs; Firebase must be
  /// initialised before the first auth event is expected.
  FirebaseAuthRepository({
    FirebaseAuthGateway? firebase,
    GoogleSignInGateway? google,
    bool isWeb = kIsWeb,
  }) : _isWeb = isWeb,
       _firebase = firebase ?? DefaultFirebaseAuthGateway(),
       _google = google ?? DefaultGoogleSignInGateway() {
    _subscription = _firebase.authStateChanges().listen(
      (user) => _emit(user == null ? const SignedOut() : SignedIn(user)),
      onError: (Object _) => _emit(const SignedOut()),
    );
  }

  final bool _isWeb;
  final FirebaseAuthGateway _firebase;
  final GoogleSignInGateway _google;
  final StreamController<AuthState> _changes =
      StreamController<AuthState>.broadcast();
  late final StreamSubscription<AuthUser?> _subscription;
  AuthState _state = const AuthUnknown();

  void _emit(AuthState state) {
    _state = state;
    _changes.add(state);
  }

  @override
  AuthState get currentState => _state;

  @override
  Stream<AuthState> watchAuthState() {
    // Released when the consumer cancels; never completes on its own.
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
    final result = await _signInWithGoogle();
    final failure = result.failureOrNull;
    if (failure != null) {
      debugPrint('[auth] Google sign-in failed: $failure');
    }
    return result;
  }

  Future<Result<AuthUser>> _signInWithGoogle() async {
    try {
      if (_isWeb) return Result.ok(await _firebase.signInWithGooglePopup());
      final idToken = await _google.authenticate();
      return Result.ok(await _firebase.signInWithGoogleIdToken(idToken));
    } on GoogleSignInException catch (e) {
      return Result.err(
        e.code == GoogleSignInExceptionCode.canceled
            ? Cancelled(e.description)
            : Unknown(
                'Google sign-in failed (${e.code.name}): ${e.description}',
              ),
      );
    } on FirebaseAuthException catch (e) {
      return Result.err(switch (e.code) {
        'popup-closed-by-user' ||
        'cancelled-popup-request' => Cancelled(e.message),
        'network-request-failed' => Offline(e.message),
        _ => Unknown('Firebase sign-in failed (${e.code}): ${e.message}'),
      });
    } on Object catch (e) {
      return Result.err(Unknown('$e'));
    }
  }

  @override
  Future<Result<void>> signOut() async {
    Object? error;
    for (final step in [if (!_isWeb) _google.signOut, _firebase.signOut]) {
      try {
        await step();
      } on Object catch (e) {
        error ??= e;
      }
    }
    return error == null
        ? const Result.ok(null)
        : Result.err(Unknown('$error'));
  }

  /// Stops listening to Firebase and closes the state stream.
  Future<void> dispose() async {
    await _subscription.cancel();
    await _changes.close();
  }
}
