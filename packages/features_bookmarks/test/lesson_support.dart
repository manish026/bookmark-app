import 'dart:async';

import 'package:features_bookmarks/features_bookmarks.dart';

/// [LessonPlayer] that records what it is told; streams are synchronous.
class FakeLessonPlayer implements LessonPlayer {
  final loads = <(String, Duration)>[];
  var isPlaying = false;
  var speed = 1.0;
  var stopped = false;
  var broken = false;

  final _positions = StreamController<Duration>.broadcast(sync: true);
  final _playing = StreamController<bool>.broadcast(sync: true);
  final _finished = StreamController<void>.broadcast(sync: true);

  List<String> get paths => [for (final (path, _) in loads) path];

  void at(Duration position) => _positions.add(position);
  void end() => _finished.add(null);
  void setPlaying(bool value) => _playing.add(isPlaying = value);

  @override
  Future<Duration?> load(
    String path, {
    required String title,
    Duration start = Duration.zero,
  }) async {
    if (broken) throw Exception('damaged');
    loads.add((path, start));
    return const Duration(seconds: 10);
  }

  @override
  void play() => setPlaying(true);

  @override
  Future<void> pause() async => setPlaying(false);

  @override
  Future<void> setSpeed(double speed) async => this.speed = speed;

  @override
  Future<void> stop() async {
    stopped = true;
    setPlaying(false);
  }

  @override
  Stream<Duration> get positions => _positions.stream;

  @override
  Stream<bool> get playing => _playing.stream;

  @override
  Stream<void> get finished => _finished.stream;
}
