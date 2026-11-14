/// Test doubles for other packages' tests. Not for production use.
library;

import 'dart:async';

import 'package:core/core.dart';

/// Controllable [AuthRepository] with scripted results.
class FakeAuthRepository implements AuthRepository {
  /// Creates a fake starting in [initialState].
  FakeAuthRepository({AuthState initialState = const SignedOut()})
    : _state = initialState;

  /// The user returned by the default [signInResult].
  static const defaultUser = AuthUser(
    uid: 'test-uid',
    email: 'test@example.com',
    displayName: 'Test User',
  );

  /// Result returned by [signInWithGoogle]. On success the state becomes
  /// [SignedIn].
  Result<AuthUser> signInResult = const Ok(defaultUser);

  /// Result returned by [signOut]. On success the state becomes [SignedOut].
  Result<void> signOutResult = const Ok(null);

  /// Number of [signInWithGoogle] calls.
  int signInCalls = 0;

  /// Number of [signOut] calls.
  int signOutCalls = 0;

  AuthState _state;
  final _changes = StreamController<AuthState>.broadcast(sync: true);

  @override
  AuthState get currentState => _state;

  @override
  Stream<AuthState> watchAuthState() => Stream.multi((controller) {
    controller.add(_state);
    final sub = _changes.stream.listen(controller.add);
    controller.onCancel = sub.cancel;
  });

  /// Pushes [state] to listeners as if the backend changed it.
  void emit(AuthState state) {
    _state = state;
    _changes.add(state);
  }

  @override
  Future<Result<AuthUser>> signInWithGoogle() async {
    signInCalls++;
    final result = signInResult;
    if (result case Ok<AuthUser>(:final value)) emit(SignedIn(value));
    return result;
  }

  @override
  Future<Result<void>> signOut() async {
    signOutCalls++;
    final result = signOutResult;
    if (result.isOk) emit(const SignedOut());
    return result;
  }

  /// Closes the underlying stream.
  Future<void> dispose() => _changes.close();
}
