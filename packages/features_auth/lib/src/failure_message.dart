import 'package:core/core.dart';

/// Maps a [Failure] to a user-facing message, or null when nothing should
/// be shown (the user cancelled). The single place sign-in errors are worded.
String? failureMessage(Failure failure) => switch (failure) {
  Cancelled() => null,
  Offline() => 'No internet connection',
  Unauthenticated() => 'Please sign in to continue',
  PermissionDenied() => "You don't have permission to do that",
  NotFound() => 'We could not find that',
  InvalidUrl() => 'That link is not valid',
  InvalidInput() => 'That input is not valid',
  MetadataUnavailable() => 'Could not load details for that link',
  Unknown() => 'Something went wrong. Please try again',
};
