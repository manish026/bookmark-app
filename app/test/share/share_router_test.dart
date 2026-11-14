import 'dart:async';

import 'package:bookmark_app/share/share_intake.dart';
import 'package:bookmark_app/share/share_router.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeIntake implements ShareIntake {
  _FakeIntake({this.initial});

  final String? initial;
  // Test fake; lives for the process.
  // ignore: close_sinks
  final controller = StreamController<String>.broadcast();

  @override
  Future<String?> getInitialShare() async => initial;

  @override
  Stream<String> get onShare => controller.stream;
}

void main() {
  late DateTime clock;
  late List<String> handled;

  setUp(() {
    clock = DateTime(2026, 11, 14, 12);
    handled = [];
  });

  ShareRouter build(_FakeIntake intake) => ShareRouter(
        intake: intake,
        onUrl: (url) async => handled.add(url),
        now: () => clock,
      );

  test('delivers the initial share', () async {
    final router = build(_FakeIntake(initial: 'https://a.com/1'));
    await router.start();
    expect(handled, ['https://a.com/1']);
    await router.dispose();
  });

  test('delivers stream shares', () async {
    final intake = _FakeIntake();
    final router = build(intake);
    await router.start();
    intake.controller
      ..add('https://a.com/1')
      ..add('https://b.com/2');
    await pumpEventQueue();
    expect(handled, ['https://a.com/1', 'https://b.com/2']);
    await router.dispose();
  });

  test('dedupes the same URL within 2 seconds, including initial', () async {
    final intake = _FakeIntake(initial: 'https://a.com/1');
    final router = build(intake);
    await router.start();
    intake.controller.add('https://a.com/1');
    await pumpEventQueue();
    expect(handled, ['https://a.com/1']);

    clock = clock.add(const Duration(milliseconds: 1999));
    intake.controller.add('https://a.com/1');
    await pumpEventQueue();
    expect(handled, hasLength(1));

    clock = clock.add(const Duration(seconds: 2));
    intake.controller.add('https://a.com/1');
    await pumpEventQueue();
    expect(handled, hasLength(2));
    await router.dispose();
  });

  test('A, B, A within the window still dedupes the second A', () async {
    final intake = _FakeIntake();
    final router = build(intake);
    await router.start();
    intake.controller
      ..add('https://a.com')
      ..add('https://b.com')
      ..add('https://a.com');
    await pumpEventQueue();
    expect(handled, ['https://a.com', 'https://b.com']);
    await router.dispose();
  });

  test('ignores blank shares and trims whitespace', () async {
    final intake = _FakeIntake(initial: '   ');
    final router = build(intake);
    await router.start();
    intake.controller
      ..add('')
      ..add(' \n')
      ..add('  https://a.com/x ');
    await pumpEventQueue();
    expect(handled, ['https://a.com/x']);
    await router.dispose();
  });

  test('nothing delivered after dispose', () async {
    final intake = _FakeIntake();
    final router = build(intake);
    await router.start();
    await router.dispose();
    intake.controller.add('https://a.com');
    await pumpEventQueue();
    expect(handled, isEmpty);
  });
}
