import 'package:core/core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The DI seam. The app overrides this with the Firebase-backed repository.
final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => throw UnimplementedError(
    'authRepositoryProvider must be overridden by the app '
    '(ProviderScope.overrides) with a concrete AuthRepository.',
  ),
);

/// Auth state, starting with the repository's current state.
final authStateProvider = StreamProvider<AuthState>((ref) async* {
  final repo = ref.watch(authRepositoryProvider);
  yield repo.currentState;
  yield* repo.watchAuthState();
});

/// The signed-in user, or null when signed out or still unknown.
final currentUserProvider = Provider<AuthUser?>(
  (ref) => switch (ref.watch(authStateProvider).value) {
    SignedIn(:final user) => user,
    _ => null,
  },
);
