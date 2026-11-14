import 'package:core/core.dart';
import 'package:features_auth/features_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('failureMessage', () {
    test('Offline', () {
      expect(failureMessage(const Offline()), 'No internet connection');
    });
    test('Cancelled is silent', () {
      expect(failureMessage(const Cancelled()), isNull);
    });
    test('other failures map to non-empty messages', () {
      for (final f in const <Failure>[
        Unauthenticated(),
        PermissionDenied(),
        NotFound(),
        InvalidUrl(),
        InvalidInput(),
        MetadataUnavailable(),
        Unknown('boom'),
      ]) {
        expect(failureMessage(f), isNotEmpty, reason: '$f');
      }
    });
    test('never leaks the developer message', () {
      expect(
        failureMessage(const Unknown('secret detail')),
        isNot(contains('secret')),
      );
    });
  });
}
