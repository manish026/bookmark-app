import 'package:core/core.dart';

/// The single place where failures become user-facing text.
String failureMessage(Failure failure) => switch (failure) {
  InvalidUrl() => "That doesn't look like a web link",
  Offline() => "You're offline. Check your connection and try again.",
  Unauthenticated() => 'Please sign in again.',
  PermissionDenied() => "You don't have permission to do that.",
  NotFound() => 'That bookmark no longer exists.',
  MetadataUnavailable() => "Couldn't load details for that link.",
  Cancelled() => 'Cancelled.',
  InvalidInput() => "That can't be saved. Check its length and try again.",
  Unknown() => 'Something went wrong. Please try again.',
};
