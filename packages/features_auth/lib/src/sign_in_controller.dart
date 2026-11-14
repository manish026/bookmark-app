import 'package:core/core.dart';
import 'package:features_auth/src/auth_providers.dart';
import 'package:features_auth/src/failure_message.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// State of the sign-in action.
sealed class SignInState {
  const SignInState();
}

/// Nothing in flight, no error.
final class SignInIdle extends SignInState {
  /// Creates a [SignInIdle].
  const SignInIdle();
}

/// A sign-in request is in flight.
final class SignInLoading extends SignInState {
  /// Creates a [SignInLoading].
  const SignInLoading();
}

/// The last attempt failed with a user-facing [message].
final class SignInError extends SignInState {
  /// Creates a [SignInError].
  const SignInError(this.message);

  /// Text to show the user.
  final String message;

  @override
  bool operator ==(Object other) =>
      other is SignInError && other.message == message;

  @override
  int get hashCode => message.hashCode;
}

/// Drives the Google sign-in action.
class SignInController extends Notifier<SignInState> {
  @override
  SignInState build() => const SignInIdle();

  /// Starts Google sign-in. Cancellation returns silently to idle.
  Future<void> signIn() async {
    if (state is SignInLoading) return;
    state = const SignInLoading();
    final result = await ref.read(authRepositoryProvider).signInWithGoogle();
    if (!ref.mounted) return;
    state = switch (result) {
      Ok() => const SignInIdle(),
      Err(:final failure) => switch (failureMessage(failure)) {
        final message? => SignInError(message),
        null => const SignInIdle(),
      },
    };
  }
}

/// Provider for [SignInController].
final signInControllerProvider =
    NotifierProvider<SignInController, SignInState>(SignInController.new);
