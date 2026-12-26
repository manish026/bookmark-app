import 'dart:async';

import 'package:features_bookmarks/features_bookmarks.dart' show LessonPlayer;
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

/// [LessonPlayer] over just_audio, with lock-screen controls. The background
/// plugin allows one player, so the app keeps this for its lifetime.
class JustAudioLessonPlayer implements LessonPlayer {
  JustAudioLessonPlayer._(this._player) {
    // Also covers pausing from the lock screen.
    _player.playingStream.listen((playing) {
      _idle?.cancel();
      _idle = playing ? null : Timer(_idleLimit, () => _player.stop().ignore());
    });
  }

  /// A paused player keeps the processor awake, so it stops after this long.
  /// Playing again picks up at the same place.
  static const _idleLimit = Duration(minutes: 5);

  /// Connects to Android's media service.
  static Future<JustAudioLessonPlayer> start() async {
    await JustAudioBackground.init(
      androidNotificationChannelId: 'dev.bookmarkinbox.app.lessons',
      androidNotificationChannelName: 'Lessons',
      androidNotificationIcon: 'drawable/ic_notification',
      // Each part is its own file, and the player counts as paused between
      // two. Android would not let it start again with the screen off.
      androidStopForegroundOnPause: false,
    );
    return JustAudioLessonPlayer._(AudioPlayer());
  }

  final AudioPlayer _player;
  Timer? _idle;

  @override
  Future<Duration?> load(
    String path, {
    required String title,
    Duration start = Duration.zero,
  }) => _player.setAudioSource(
    AudioSource.file(
      path,
      tag: MediaItem(id: path, title: title),
    ),
    initialPosition: start,
  );

  @override
  void play() => _player.play().ignore();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> stop() => _player.stop();

  @override
  Stream<Duration> get positions => _player.positionStream;

  @override
  Stream<bool> get playing => _player.playingStream;

  @override
  Stream<void> get finished => _player.processingStateStream.where(
    (state) => state == ProcessingState.completed,
  );
}
