import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:features_auth/features_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late FakeAuthRepository repo;
  late ProviderContainer container;

  setUp(() {
    repo = FakeAuthRepository();
    container = ProviderContainer(
      overrides: [authRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(() {
      container.dispose();
      repo.dispose();
    });
  });

  SignInState read() => container.read(signInControllerProvider);

  test('authRepositoryProvider throws until overridden', () {
    final bare = ProviderContainer();
    addTearDown(bare.dispose);
    expect(
      () => bare.read(authRepositoryProvider),
      throwsA(
        predicate(
          (Object e) =>
              e.toString().contains('UnimplementedError') ||
              e.toString().contains('authRepositoryProvider'),
        ),
      ),
    );
  });

  test('starts idle', () {
    expect(read(), isA<SignInIdle>());
  });

  test('success returns to idle and signs in', () async {
    await container.read(signInControllerProvider.notifier).signIn();
    expect(read(), isA<SignInIdle>());
    expect(repo.signInCalls, 1);
    expect(repo.currentState, isA<SignedIn>());
  });

  test('is loading while the request is in flight', () async {
    final future = container.read(signInControllerProvider.notifier).signIn();
    expect(read(), isA<SignInLoading>());
    await future;
  });

  test('cancelled is silent', () async {
    repo.signInResult = const Err(Cancelled());
    await container.read(signInControllerProvider.notifier).signIn();
    expect(read(), isA<SignInIdle>());
  });

  test('offline shows mapped message', () async {
    repo.signInResult = const Err(Offline());
    await container.read(signInControllerProvider.notifier).signIn();
    expect(read(), const SignInError('No internet connection'));
  });

  test('a new attempt clears the previous error', () async {
    repo.signInResult = const Err(Offline());
    final c = container.read(signInControllerProvider.notifier);
    await c.signIn();
    repo.signInResult = const Err(Cancelled());
    await c.signIn();
    expect(read(), isA<SignInIdle>());
  });

  test('ignores re-entrant calls while loading', () async {
    final c = container.read(signInControllerProvider.notifier);
    final first = c.signIn();
    await c.signIn();
    await first;
    expect(repo.signInCalls, 1);
  });

  test('providers derive from the repository', () async {
    final sub = container.listen(authStateProvider, (_, _) {});
    addTearDown(sub.close);
    await container.read(authStateProvider.future);
    expect(container.read(currentUserProvider), isNull);
    repo.emit(const SignedIn(FakeAuthRepository.defaultUser));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(currentUserProvider), FakeAuthRepository.defaultUser);
  });
}
