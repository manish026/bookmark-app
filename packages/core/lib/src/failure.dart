/// Typed failures that cross package boundaries. UI maps these to messages.
sealed class Failure {
  const Failure([this.message]);

  /// Optional developer-facing detail. Never shown verbatim to users.
  final String? message;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is Failure &&
      other.message == message;

  @override
  int get hashCode => Object.hash(runtimeType, message);

  @override
  String toString() => '$runtimeType(${message ?? ''})';
}

/// The URL is not a valid http(s) URL.
final class InvalidUrl extends Failure {
  /// Creates an [InvalidUrl].
  const InvalidUrl([super.message]);
}

/// The operation needs network access and there is none.
final class Offline extends Failure {
  /// Creates an [Offline].
  const Offline([super.message]);
}

/// The operation needs a signed-in user.
final class Unauthenticated extends Failure {
  /// Creates an [Unauthenticated].
  const Unauthenticated([super.message]);
}

/// The backend refused the operation (security rules).
final class PermissionDenied extends Failure {
  /// Creates a [PermissionDenied].
  const PermissionDenied([super.message]);
}

/// The requested item does not exist.
final class NotFound extends Failure {
  /// Creates a [NotFound].
  const NotFound([super.message]);
}

/// The metadata could not be fetched (timeout, blocked, unparsable).
final class MetadataUnavailable extends Failure {
  /// Creates a [MetadataUnavailable].
  const MetadataUnavailable([super.message]);
}

/// The user cancelled an interactive flow such as Google sign-in.
final class Cancelled extends Failure {
  /// Creates a [Cancelled].
  const Cancelled([super.message]);
}

/// The input breaks a limit or format the store enforces (for example more
/// than 20 tags, or a tag over 40 characters).
final class InvalidInput extends Failure {
  /// Creates an [InvalidInput].
  const InvalidInput([super.message]);
}

/// Anything unexpected.
final class Unknown extends Failure {
  /// Creates an [Unknown].
  const Unknown([super.message]);
}
