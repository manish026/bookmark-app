import 'dart:convert';

import 'package:bookmark_app/dev/emulator_google_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'authenticate returns an unsigned token the Auth emulator accepts',
    () async {
      final token = await EmulatorGoogleSignInGateway().authenticate();
      final claims = jsonDecode(token) as Map<String, dynamic>;
      expect(claims['sub'], isNotEmpty);
      expect(claims['email'], 'dev@bookmark.test');
      expect(claims['email_verified'], true);
    },
  );

  test('a custom email yields a different account', () async {
    final token = await EmulatorGoogleSignInGateway(
      email: 'other@bookmark.test',
    ).authenticate();
    final claims = jsonDecode(token) as Map<String, dynamic>;
    expect(claims['email'], 'other@bookmark.test');
    expect(claims['sub'], isNot(equals('dev-user-dev@bookmark.test')));
  });

  test('signOut completes', () async {
    await expectLater(EmulatorGoogleSignInGateway().signOut(), completes);
  });
}
