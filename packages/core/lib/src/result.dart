import 'package:core/src/failure.dart';

/// Either a success value or a [Failure]. Errors are values, never thrown
/// across package boundaries.
sealed class Result<T> {
  const Result();

  /// Success constructor.
  const factory Result.ok(T value) = Ok<T>;

  /// Failure constructor.
  const factory Result.err(Failure failure) = Err<T>;

  /// True when this is an [Ok].
  bool get isOk => this is Ok<T>;

  /// The value, or null on failure.
  T? get valueOrNull => switch (this) {
    Ok<T>(:final value) => value,
    Err<T>() => null,
  };

  /// The failure, or null on success.
  Failure? get failureOrNull => switch (this) {
    Ok<T>() => null,
    Err<T>(:final failure) => failure,
  };

  /// Folds both cases into a single value.
  R when<R>({
    required R Function(T value) ok,
    required R Function(Failure failure) err,
  }) => switch (this) {
    Ok<T>(:final value) => ok(value),
    Err<T>(:final failure) => err(failure),
  };

  /// Transforms the success value.
  Result<R> map<R>(R Function(T value) transform) => switch (this) {
    Ok<T>(:final value) => Result.ok(transform(value)),
    Err<T>(:final failure) => Result.err(failure),
  };
}

/// Success case.
final class Ok<T> extends Result<T> {
  /// Creates a success.
  const Ok(this.value);

  /// The wrapped value.
  final T value;

  @override
  bool operator ==(Object other) => other is Ok<T> && other.value == value;

  @override
  int get hashCode => Object.hash(Ok, value);
}

/// Failure case.
final class Err<T> extends Result<T> {
  /// Creates a failure.
  const Err(this.failure);

  /// The wrapped failure.
  final Failure failure;

  @override
  bool operator ==(Object other) => other is Err<T> && other.failure == failure;

  @override
  int get hashCode => Object.hash(Err, failure);
}
