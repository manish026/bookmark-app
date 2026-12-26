import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'lesson_support.dart';

void main() {
  late FakeLessonService service;
  late InMemoryLessonStore store;
  late FakeLessonPlayer player;
  late int finishes;
  setUp(() {
    service = FakeLessonService();
    store = InMemoryLessonStore();
    player = FakeLessonPlayer();
    finishes = 0;
  });

  LessonController make({LessonLanguage phone = LessonLanguage.en}) =>
      LessonController(
        id: 'a',
        title: 'T',
        write: (language) => service.write(makeBookmark('a'), language),
        service: service,
        store: store,
        player: player,
        defaultLanguage: phone,
        onFinished: () => finishes++,
      );
  Future<void> settle() => pumpEventQueue();
  Future<LessonController> started() async {
    final c = make();
    unawaited(c.start());
    await settle();
    return c;
  }

  test('teaches at once and speaks only two parts ahead', () async {
    final c = await started();
    expect(c.playing && player.isPlaying && !c.waiting, isTrue);
    expect(player.paths, ['a/en/0']);
    expect(service.speaks, ['en one', 'en two', 'en three']);
    player.end();
    await settle();
    expect(player.paths, ['a/en/0', 'a/en/1']);
    expect(service.speaks, ['en one', 'en two', 'en three', 'en four']);
    expect(c.part, 1);
  });

  test('starts in the language of the phone, then the last choice', () async {
    final first = make(phone: LessonLanguage.hi);
    await first.start();
    expect(service.writes, [LessonLanguage.hi]);
    await first.switchLanguage(LessonLanguage.en);
    first.dispose();
    await make(phone: LessonLanguage.hi).start();
    // The stored English lesson, not a new one.
    expect(service.writes, [LessonLanguage.hi, LessonLanguage.en]);
    expect(player.paths.last, 'a/en/0');
  });

  test('waits when the next part is not spoken yet', () async {
    final gate = Completer<void>();
    service.speechGate = gate;
    final c = await started();
    expect(c.waiting, isTrue);
    expect(player.loads, isEmpty);
    await c.toggle(); // The user does not want it to start by itself.
    gate.complete();
    await settle();
    expect(player.paths, ['a/en/0']);
    expect(player.isPlaying, isFalse);
    await c.toggle();
    expect(player.isPlaying, isTrue);
  });

  test('makes no late sound after leaving or switching language', () async {
    final gate = Completer<void>();
    service.speechGate = gate;
    final left = await started();
    left.dispose();
    gate.complete();
    await settle();
    expect(player.loads, isEmpty);
    expect(player.stopped, isTrue);

    final second = Completer<void>();
    service.speechGate = second;
    store = InMemoryLessonStore();
    final c = await started();
    unawaited(c.switchLanguage(LessonLanguage.hi));
    await settle();
    second.complete();
    await settle();
    expect(player.paths, ['a/hi/0']);
    expect(c.lesson!.language, LessonLanguage.hi);
  });

  test(
    'a part that cannot be spoken keeps its text and can be retried',
    () async {
      final c = await started();
      store.audioPaths.remove('a/en/2');
      c.dispose();
      service.spoken = const Result.err(Offline());
      final again = await started();
      expect(again.speechFailure, isNull, reason: 'stored parts play offline');
      unawaited(again.playPart(2));
      await settle();
      expect(again.speechFailure, isA<Offline>());
      expect(again.lesson, isNotNull);
      expect(again.playing || player.isPlaying, isFalse);
      service.spoken = null;
      unawaited(again.retry());
      await settle();
      expect(again.speechFailure, isNull);
      expect(player.paths.last, 'a/en/2');
      expect(player.isPlaying, isTrue);
    },
  );

  test('a lesson that cannot be written can be tried again', () async {
    service.written = const Result.err(Offline());
    final c = await started();
    expect(c.failure, isA<Offline>());
    service.written = null;
    await c.retry();
    expect(c.failure, isNull);
    expect(player.isPlaying, isTrue);
  });

  test('writes the lesson again, once, when the service disowns it', () async {
    service.spoken = const Result.err(InvalidInput());
    final c = await started();
    expect(service.writes, hasLength(2));
    expect(c.speechFailure, isA<InvalidInput>());
  });

  test('a damaged file stops with a reason', () async {
    player.broken = true;
    final c = await started();
    expect(c.speechFailure, isA<Unknown>());
    expect(c.playing, isFalse);
  });

  test('goes on where it was left', () async {
    final c = await started();
    player.end();
    await settle();
    player.at(const Duration(seconds: 5));
    expect(c.progress, closeTo(1.5 / 4, 0.001));
    c.dispose();
    final again = await started();
    expect(again.part, 1);
    expect(player.loads.last, ('a/en/1', const Duration(seconds: 5)));
  });

  test('ends, reports it, and starts over next time', () async {
    final c = await started();
    await c.playPart(3);
    player.at(const Duration(seconds: 9));
    player.end();
    expect((c.finished, c.progress, finishes), (true, 1.0, 1));
    expect(player.isPlaying, isFalse);
    c.dispose();
    await settle();
    expect(store.places['a/en'], (part: 0, position: Duration.zero));
    final again = await started();
    player.end();
    await settle();
    expect(again.part, 1);
  });

  test('follows the lock screen, and keeps the speed', () async {
    final c = await started();
    player.setPlaying(false);
    expect(c.playing, isFalse);
    await c.toggle();
    await c.nextSpeed();
    player.end();
    await settle();
    expect(player.speed, 1.25);
    await c.nextSpeed();
    await c.nextSpeed();
    expect(c.speed, 1.0);
  });
}
