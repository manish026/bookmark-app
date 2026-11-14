import 'package:auth/auth.dart';
import 'package:core/core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockUser extends Mock implements User {}

void main() {
  test('maps uid, email and displayName', () {
    final user = MockUser();
    when(() => user.uid).thenReturn('u1');
    when(() => user.email).thenReturn('a@x.com');
    when(() => user.displayName).thenReturn('Alice');

    expect(
      authUserFromFirebase(user),
      const AuthUser(uid: 'u1', email: 'a@x.com', displayName: 'Alice'),
    );
  });

  test('keeps missing email and displayName null', () {
    final user = MockUser();
    when(() => user.uid).thenReturn('u2');
    when(() => user.email).thenReturn(null);
    when(() => user.displayName).thenReturn(null);

    expect(authUserFromFirebase(user), const AuthUser(uid: 'u2'));
  });
}
