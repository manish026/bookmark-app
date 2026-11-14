import 'package:auth/auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockFirebaseGateway extends Mock implements FirebaseAuthGateway {}

void main() {
  late MockFirebaseGateway gateway;

  setUp(() {
    gateway = MockFirebaseGateway();
    when(() => gateway.useUserAccessGroup(any())).thenAnswer((_) async {});
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    test('sets the access group on $platform', () async {
      await configureSharedKeychain(
        'TEAM.group.bookmark',
        gateway: gateway,
        platform: platform,
      );

      verify(() => gateway.useUserAccessGroup('TEAM.group.bookmark')).called(1);
    });
  }

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.linux,
    TargetPlatform.windows,
    TargetPlatform.fuchsia,
  ]) {
    test('is a no-op on $platform', () async {
      await configureSharedKeychain(
        'TEAM.group.bookmark',
        gateway: gateway,
        platform: platform,
      );

      verifyNever(() => gateway.useUserAccessGroup(any()));
    });
  }

  test('is a no-op on web even if the host reports iOS', () async {
    await configureSharedKeychain(
      'TEAM.group.bookmark',
      gateway: gateway,
      platform: TargetPlatform.iOS,
      isWeb: true,
    );

    verifyNever(() => gateway.useUserAccessGroup(any()));
  });
}
