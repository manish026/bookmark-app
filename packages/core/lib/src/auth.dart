import 'package:core/src/result.dart';

/// The signed-in user as the rest of the app sees them.
final class AuthUser {
  /// Creates an [AuthUser].
  const AuthUser({required this.uid, this.email, this.displayName});

  /// Stable Firebase uid. Partition key for all user data.
  final String uid;

  /// Email, if the provider shared one.
  final String? email;

  /// Display name, if the provider shared one.
  final String? displayName;

  @override
  bool operator ==(Object other) =>
      other is AuthUser &&
      other.uid == uid &&
      other.email == email &&
      other.displayName == displayName;

  @override
  int get hashCode => Object.hash(uid, email, displayName);
}

/// Authentication state. [AuthUnknown] only exists until the first check.
sealed class AuthState {
  const AuthState();
}

/// Session restore has not finished yet.
final class AuthUnknown extends AuthState {
  /// Creates an [AuthUnknown].
  const AuthUnknown();
}

/// No user is signed in.
final class SignedOut extends AuthState {
  /// Creates a [SignedOut].
  const SignedOut();
}

/// A user is signed in.
final class SignedIn extends AuthState {
  /// Creates a [SignedIn].
  const SignedIn(this.user);

  /// The signed-in user.
  final AuthUser user;

  @override
  bool operator ==(Object other) => other is SignedIn && other.user == user;

  @override
  int get hashCode => user.hashCode;
}

/// Authentication boundary. Implemented with FlutterFire in the `auth`
/// package; faked in tests.
abstract interface class AuthRepository {
  /// Emits the current state immediately, then every change.
  Stream<AuthState> watchAuthState();

  /// The current state without waiting for the stream.
  AuthState get currentState;

  /// Interactive Google sign-in. [Cancelled] when the user backs out.
  Future<Result<AuthUser>> signInWithGoogle();

  /// Signs out of Firebase and Google.
  Future<Result<void>> signOut();
}
