import 'package:core/core.dart';
import 'package:features_auth/src/auth_providers.dart';
import 'package:features_auth/src/sign_in_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Shows [child] only while signed in; otherwise a splash or sign-in screen.
class AuthGate extends ConsumerWidget {
  /// Creates an [AuthGate].
  const AuthGate({required this.child, super.key});

  /// The protected content.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authStateProvider);
    return switch (auth.value) {
      SignedIn() => child,
      SignedOut() => const SignInScreen(),
      AuthUnknown() || null =>
        auth.hasError
            ? const SignInScreen()
            : const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}
