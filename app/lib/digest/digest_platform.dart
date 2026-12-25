import 'package:flutter/foundation.dart';

/// What the digest needs from the phone. Faked in tests.
abstract interface class DigestPlatform {
  /// Turns true when the user taps the digest notification, also when that
  /// started the app. Whoever shows the digest sets it back to false.
  ValueNotifier<bool> get opened;

  /// Prepares notifications and background work.
  Future<void> start();

  /// Asks to show notifications if not decided yet. Returns whether allowed.
  Future<bool> allowNotifications();

  /// Runs the digest job for [day] at [due], and shows [title] and [lines]
  /// soon after if the job could not run by then (battery saver). Replaces an
  /// earlier schedule.
  Future<void> schedule(
    String day,
    DateTime due, {
    required String title,
    required List<String> lines,
  });

  /// Drops the schedule for [day].
  Future<void> cancel(String day);

  /// Shows the digest notification in place of the scheduled one.
  Future<void> show({required String title, required List<String> lines});
}
