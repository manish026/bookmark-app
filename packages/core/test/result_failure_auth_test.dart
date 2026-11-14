import 'package:core/core.dart';
import 'package:core/testing.dart';
import 'package:test/test.dart';

void main() {
  group('Result', () {
    test('ok exposes value', () {
      const r = Result<int>.ok(3);
      expect(r.isOk, isTrue);
      expect(r.valueOrNull, 3);
      expect(r.failureOrNull, isNull);
    });

    test('err exposes failure', () {
      const r = Result<int>.err(Offline('x'));
      expect(r.isOk, isFalse);
      expect(r.valueOrNull, isNull);
      expect(r.failureOrNull, const Offline('x'));
    });

    test('when folds both cases', () {
      expect(
        const Result<int>.ok(2).when(ok: (v) => 'v$v', err: (_) => 'e'),
        'v2',
      );
      expect(
        const Result<int>.err(Unknown())
            .when(ok: (v) => 'v$v', err: (f) => '$f'),
        'Unknown()',
      );
    });

    test('map transforms ok and passes err through', () {
      expect(const Result<int>.ok(2).map((v) => v * 2), const Ok(4));
      expect(
        const Result<int>.err(Offline()).map((v) => v * 2),
        const Err<int>(Offline()),
      );
    });

    test('equality and hashCode', () {
      expect(const Ok(1), const Ok(1));
      expect(const Ok(1).hashCode, const Ok(1).hashCode);
      expect(const Ok(1) == const Ok(2), isFalse);
      expect(
        const Err<int>(Offline()).hashCode,
        const Err<int>(Offline()).hashCode,
      );
    });
  });

  group('Failure', () {
    test('equal only for same type and message', () {
      expect(const InvalidUrl('a'), const InvalidUrl('a'));
      expect(const InvalidUrl('a') == const InvalidUrl('b'), isFalse);
      expect(const InvalidUrl('a') == const Offline('a'), isFalse);
      expect(const Offline('a').hashCode, const Offline('a').hashCode);
    });

    test('toString includes type and message', () {
      expect(const NotFound('gone').toString(), 'NotFound(gone)');
      expect(const Cancelled().toString(), 'Cancelled()');
    });

    test('every failure type is distinct', () {
      const all = <Failure>[
        InvalidUrl(),
        Offline(),
        Unauthenticated(),
        PermissionDenied(),
        NotFound(),
        MetadataUnavailable(),
        Cancelled(),
        InvalidInput(),
        Unknown(),
      ];
      expect(all.toSet().length, all.length);
    });
  });

  group('AuthState', () {
    const user = AuthUser(uid: 'u1', email: 'a@b.c', displayName: 'A');

    test('AuthUser value equality', () {
      expect(user, const AuthUser(uid: 'u1', email: 'a@b.c', displayName: 'A'));
      expect(user == const AuthUser(uid: 'u2'), isFalse);
      expect(
        user.hashCode,
        const AuthUser(uid: 'u1', email: 'a@b.c', displayName: 'A').hashCode,
      );
    });

    test('SignedIn equality follows user', () {
      expect(const SignedIn(user), const SignedIn(user));
      expect(const SignedIn(user).hashCode, const SignedIn(user).hashCode);
      expect(
        const SignedIn(user) == const SignedIn(AuthUser(uid: 'x')),
        isFalse,
      );
    });

    test('exhaustive switch over states', () {
      String describe(AuthState s) => switch (s) {
        AuthUnknown() => 'unknown',
        SignedOut() => 'out',
        SignedIn(:final user) => 'in:${user.uid}',
      };
      expect(describe(const AuthUnknown()), 'unknown');
      expect(describe(const SignedOut()), 'out');
      expect(describe(const SignedIn(user)), 'in:u1');
    });
  });

  group('FakeAuthRepository', () {
    test('stream emits current state first, then changes', () async {
      final fake = FakeAuthRepository();
      final seen = <AuthState>[];
      final sub = fake.watchAuthState().listen(seen.add);
      fake.emit(const AuthUnknown());
      await Future<void>.delayed(Duration.zero);
      expect(seen, [const SignedOut(), const AuthUnknown()]);
      await sub.cancel();
      await fake.dispose();
    });

    test('sign-in success moves to SignedIn and counts calls', () async {
      final fake = FakeAuthRepository();
      final result = await fake.signInWithGoogle();
      expect(result.valueOrNull, FakeAuthRepository.defaultUser);
      expect(fake.currentState, const SignedIn(FakeAuthRepository.defaultUser));
      expect(fake.signInCalls, 1);
      await fake.dispose();
    });

    test('scripted sign-in failure keeps state', () async {
      final fake = FakeAuthRepository()..signInResult = const Err(Cancelled());
      final result = await fake.signInWithGoogle();
      expect(result.failureOrNull, const Cancelled());
      expect(fake.currentState, const SignedOut());
      await fake.dispose();
    });

    test('sign-out success moves to SignedOut; failure keeps state', () async {
      final fake = FakeAuthRepository(
        initialState: const SignedIn(FakeAuthRepository.defaultUser),
      );
      fake.signOutResult = const Err(Unknown('boom'));
      expect((await fake.signOut()).failureOrNull, const Unknown('boom'));
      expect(fake.currentState, isA<SignedIn>());
      fake.signOutResult = const Ok(null);
      expect((await fake.signOut()).isOk, isTrue);
      expect(fake.currentState, const SignedOut());
      expect(fake.signOutCalls, 2);
      await fake.dispose();
    });
  });
}
