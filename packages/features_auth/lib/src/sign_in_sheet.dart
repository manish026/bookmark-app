import 'package:core/core.dart';
import 'package:features_auth/src/auth_providers.dart';
import 'package:features_auth/src/sign_in_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the optional sign-in sheet. Completes with true when the user
/// signed in successfully, false when it was dismissed.
Future<bool> showSignInSheet(BuildContext context) async {
  final signedIn = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => const SignInSheet(),
  );
  return signedIn ?? false;
}

/// Bottom-sheet content offering Google sign-in with the value proposition.
/// Pops with true once the auth state becomes signed in.
class SignInSheet extends ConsumerWidget {
  /// Creates a [SignInSheet].
  const SignInSheet({super.key});

  static const _bullets = [
    (Icons.devices, 'Your links on every device'),
    (Icons.shield_outlined, 'Never lose a save'),
    (Icons.bolt, 'Free, one tap'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(authStateProvider, (_, next) {
      if (next.value is SignedIn) Navigator.of(context).pop(true);
    });
    final state = ref.watch(signInControllerProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final loading = state is SignInLoading;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Keep your links safe', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 16),
            for (final (icon, text) in _bullets)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          icon,
                          size: 20,
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(text, style: theme.textTheme.bodyLarge),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: loading
                  ? null
                  : () => ref.read(signInControllerProvider.notifier).signIn(),
              icon: loading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login),
              label: const Text('Continue with Google'),
            ),
            if (state case SignInError(:final message)) ...[
              const SizedBox(height: 12),
              Semantics(
                liveRegion: true,
                label: message,
                excludeSemantics: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    );
  }
}
