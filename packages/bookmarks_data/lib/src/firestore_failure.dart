import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:core/core.dart';

/// Maps any error thrown by Firestore into a typed [Failure].
Failure mapFirestoreError(Object error) {
  if (error is TimeoutException) return Offline(error.message);
  if (error is FirebaseException) {
    return switch (error.code) {
      'permission-denied' => PermissionDenied(error.message),
      'unavailable' || 'network-request-failed' => Offline(error.message),
      'unauthenticated' => Unauthenticated(error.message),
      'not-found' => NotFound(error.message),
      _ => Unknown('${error.code}: ${error.message}'),
    };
  }
  return Unknown(error.toString());
}
