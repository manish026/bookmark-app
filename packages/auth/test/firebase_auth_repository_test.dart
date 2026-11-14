import 'dart:async';

import 'package:auth/auth.dart';
import 'package:core/core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';

class MockFirebaseGateway extends Mock implements FirebaseAuthGateway {}

class MockGoogleGateway extends Mock implements GoogleSignInGateway {}

const _alice = AuthUser(uid: 'u1', email: 'a@x.com', displayName: 'Alice');

FirebaseAuthException _firebaseError(String code) =>
    // ignore: invalid_use_of_protected_member
    FirebaseAuthException(code: code, message: 'boom $code');

void main() {
  late MockFirebaseGateway firebase;
  late MockGoogleGateway google;
  late StreamController<AuthUser?> events;

  setUp(() {
    firebase = MockFirebaseGateway();
    google = MockGoogleGateway();
    events = StreamController<AuthUser?>.broadcast();
    when(firebase.authStateChanges).thenAnswer((_) => events.stream);
    when(() => firebase.signOut()).thenAnswer((_) async {});
    when(() => google.signOut()).thenAnswer((_) async {});
  });

  tearDown(() => events.close());

  FirebaseAuthRepository build({bool isWeb = false}) =>
      FirebaseAuthRepository(firebase: firebase, google: google, isWeb: isWeb);

  group('auth state', () {
    test('is AuthUnknown until the first event', () async {
      final repo = build();
      addTearDown(repo.dispose);
      expect(repo.currentState, const AuthUnknown());

      final states = <AuthState>[];
      final sub = repo.watchAuthState().listen(states.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      expect(states, [const AuthUnknown()]);
    });

    test('maps a user to SignedIn and null to SignedOut', () async {
      final repo = build();
      addTearDown(repo.dispose);
      final states = <AuthState>[];
      final sub = repo.watchAuthState().listen(states.add);
      addTearDown(sub.cancel);

      events.add(_alice);
      await pumpEventQueue();
      expect(repo.currentState, const SignedIn(_alice));

      events.add(null);
      await pumpEventQueue();
      expect(repo.currentState, const SignedOut());
      expect(states, [
        const AuthUnknown(),
        const SignedIn(_alice),
        const SignedOut(),
      ]);
    });

    test('a late listener first receives the current state', () async {
      final repo = build();
      addTearDown(repo.dispose);
      events.add(null);
      await pumpEventQueue();

      final first = await repo.watchAuthState().first;
      expect(first, const SignedOut());
    });

    test('a stream error becomes SignedOut', () async {
      final repo = build();
      addTearDown(repo.dispose);
      events.addError(StateError('x'));
      await pumpEventQueue();
      expect(repo.currentState, const SignedOut());
    });

    test('dispose cancels the Firebase subscription', () async {
      final repo = build();
      expect(events.hasListener, isTrue);
      await repo.dispose();
      expect(events.hasListener, isFalse);
    });
  });

  group('signInWithGoogle', () {
    test('returns Ok(AuthUser) on success', () async {
      when(() => google.authenticate()).thenAnswer((_) async => 'id-token');
      when(() => firebase.signInWithGoogleIdToken('id-token'))
          .thenAnswer((_) async => _alice);

      final result = await build().signInWithGoogle();

      expect(result, const Ok<AuthUser>(_alice));
      verify(() => firebase.signInWithGoogleIdToken('id-token')).called(1);
    });

    test('maps a user abort to Cancelled', () async {
      when(() => google.authenticate()).thenThrow(
        const GoogleSignInException(code: GoogleSignInExceptionCode.canceled),
      );

      final result = await build().signInWithGoogle();

      expect(result.failureOrNull, isA<Cancelled>());
      verifyNever(() => firebase.signInWithGoogleIdToken(any()));
    });

    test('maps other Google exceptions to Unknown with a message', () async {
      when(() => google.authenticate()).thenThrow(
        const GoogleSignInException(
          code: GoogleSignInExceptionCode.clientConfigurationError,
          description: 'bad client id',
        ),
      );

      final failure = (await build().signInWithGoogle()).failureOrNull;

      expect(failure, isA<Unknown>());
      expect(failure!.message, contains('bad client id'));
    });

    test('maps network-request-failed to Offline', () async {
      when(() => google.authenticate()).thenAnswer((_) async => 't');
      when(() => firebase.signInWithGoogleIdToken(any()))
          .thenThrow(_firebaseError('network-request-failed'));

      final result = await build().signInWithGoogle();

      expect(result.failureOrNull, isA<Offline>());
    });

    test('maps other FirebaseAuthExceptions to Unknown', () async {
      when(() => google.authenticate()).thenAnswer((_) async => 't');
      when(
        () => firebase.signInWithGoogleIdToken(any()),
      ).thenThrow(_firebaseError('account-exists-with-different-credential'));

      final failure = (await build().signInWithGoogle()).failureOrNull;

      expect(failure, isA<Unknown>());
      expect(
        failure!.message,
        contains('account-exists-with-different-credential'),
      );
    });

    test('maps any other error to Unknown instead of throwing', () async {
      when(() => google.authenticate()).thenThrow(StateError('weird'));

      final failure = (await build().signInWithGoogle()).failureOrNull;

      expect(failure, isA<Unknown>());
      expect(failure!.message, contains('weird'));
    });
  });

  group('signOut', () {
    test('signs out of Firebase and Google', () async {
      final result = await build().signOut();

      expect(result.isOk, isTrue);
      verify(() => firebase.signOut()).called(1);
      verify(() => google.signOut()).called(1);
    });

    test('returns Err(Unknown) when Firebase fails', () async {
      when(() => firebase.signOut()).thenThrow(_firebaseError('internal'));

      final failure = (await build().signOut()).failureOrNull;

      expect(failure, isA<Unknown>());
    });

    test('returns Err(Unknown) when Google fails', () async {
      when(() => google.signOut()).thenThrow(StateError('google down'));

      final failure = (await build().signOut()).failureOrNull;

      expect(failure, isA<Unknown>());
      expect(failure!.message, contains('google down'));
    });

    test('still signs out of Firebase when Google fails', () async {
      when(() => google.signOut()).thenThrow(StateError('google down'));

      await build().signOut();

      verify(() => firebase.signOut()).called(1);
    });
  });

  group('web', () {
    test('signs in through the popup and never touches Google', () async {
      when(firebase.signInWithGooglePopup).thenAnswer((_) async => _alice);

      final result = await build(isWeb: true).signInWithGoogle();

      expect(result, const Ok<AuthUser>(_alice));
      verifyNever(() => google.authenticate());
    });

    for (final code in ['popup-closed-by-user', 'cancelled-popup-request']) {
      test('maps $code to Cancelled', () async {
        when(firebase.signInWithGooglePopup).thenThrow(_firebaseError(code));

        final result = await build(isWeb: true).signInWithGoogle();

        expect(result.failureOrNull, isA<Cancelled>());
      });
    }

    test('maps network-request-failed to Offline', () async {
      when(firebase.signInWithGooglePopup)
          .thenThrow(_firebaseError('network-request-failed'));

      final result = await build(isWeb: true).signInWithGoogle();

      expect(result.failureOrNull, isA<Offline>());
    });

    test('maps other errors to Unknown', () async {
      when(firebase.signInWithGooglePopup)
          .thenThrow(_firebaseError('popup-blocked'));

      final result = await build(isWeb: true).signInWithGoogle();

      expect(result.failureOrNull, isA<Unknown>());
    });

    test('signOut signs out of Firebase only', () async {
      final result = await build(isWeb: true).signOut();

      expect(result.isOk, isTrue);
      verify(() => firebase.signOut()).called(1);
      verifyNever(() => google.signOut());
    });

    test('signOut failure is Unknown', () async {
      when(() => firebase.signOut()).thenThrow(_firebaseError('internal'));

      final result = await build(isWeb: true).signOut();

      expect(result.failureOrNull, isA<Unknown>());
    });
  });
}
