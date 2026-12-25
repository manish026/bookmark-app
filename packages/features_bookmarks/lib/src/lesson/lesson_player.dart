/// Plays the speech of one lesson part at a time, also with the screen off.
abstract interface class LessonPlayer {
  /// Loads the file at [path] in place of the current one, without starting
  /// it if the player is paused. [title] shows on the lock screen. Returns the
  /// length if known. Throws when the file cannot be played.
  Future<Duration?> load(
    String path, {
    required String title,
    Duration start = Duration.zero,
  });

  /// Starts or resumes; returns without waiting for the end.
  void play();

  /// Pauses.
  Future<void> pause();

  /// Sets the speed; 1 is normal.
  Future<void> setSpeed(double speed);

  /// Stops and drops the lock-screen controls.
  Future<void> stop();

  /// Position in the current part.
  Stream<Duration> get positions;

  /// Whether it plays; also changes from the lock screen or a phone call.
  Stream<bool> get playing;

  /// Fires when the current part has ended.
  Stream<void> get finished;
}
