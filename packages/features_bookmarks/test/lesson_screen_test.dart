import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'lesson_support.dart';

void main() {
  late Harness h;
  late FakeLessonService service;
  late InMemoryLessonStore store;
  late FakeLessonPlayer player;
  setUp(() {
    h = Harness();
    service = FakeLessonService();
    store = InMemoryLessonStore();
    player = FakeLessonPlayer();
  });

  Future<void> show(
    WidgetTester tester,
    Bookmark b, {
    bool enabled = true,
  }) async {
    await h.repo.upsert(b);
    await tester.pumpWidget(
      h.app(
        const BookmarkListScreen(),
        lessons: enabled
            ? (service: service, store: store, player: player)
            : null,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.tap(what);
    await settle(tester);
  }

  Finder learn() => find.text('Learn');

  testWidgets('nothing is made until Learn is tapped', (tester) async {
    await show(tester, makeBookmark('a', title: 'T'));
    expect(service.writes, isEmpty);
    await tap(tester, learn());
    expect(service.writes, hasLength(1));
    expect(find.text('en one'), findsOneWidget);
    expect(service.speaks, isEmpty);
    await tap(tester, find.byTooltip('Play'));
    expect(find.text('Part 1 of 4'), findsOneWidget);
    expect(player.isPlaying, isTrue);
    expect(h.opener.opened, isEmpty);
    expect(h.repo.snapshot.single.tags, ['ai']);
  });

  testWidgets('own tags stay', (tester) async {
    await show(tester, makeBookmark('a', title: 'T', tags: ['mine']));
    await tap(tester, learn());
    expect(h.repo.snapshot.single.tags, ['mine']);
  });

  testWidgets('pause, speed, another part, the original', (tester) async {
    await show(tester, makeBookmark('a', title: 'T'));
    await tap(tester, learn());
    await tap(tester, find.byTooltip('Play'));
    await tap(tester, find.byTooltip('Pause'));
    expect(player.isPlaying, isFalse);
    await tap(tester, find.text('1x'));
    expect(find.text('1.25x'), findsOneWidget);
    await tap(tester, find.text('en three'));
    expect(find.text('Part 3 of 4'), findsOneWidget);
    expect(player.isPlaying, isTrue);
    await tap(tester, find.byTooltip('Open original'));
    expect(h.opener.opened.single.toString(), 'https://example.com/a');
  });

  testWidgets('switches to Hindi and stops on leaving', (tester) async {
    await show(tester, makeBookmark('a', title: 'T'));
    await tap(tester, learn());
    await tap(tester, find.text('हिन्दी'));
    expect(find.text('hi one'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    expect(player.stopped, isTrue);
  });

  testWidgets('finishing marks the link read, but not an archived one', (
    tester,
  ) async {
    for (final (before, after) in [
      (BookmarkStatus.unread, BookmarkStatus.read),
      (BookmarkStatus.archived, BookmarkStatus.archived),
    ]) {
      h = Harness();
      final b = makeBookmark('a', title: 'T', readState: before);
      await h.repo.upsert(b);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        h.app(
          LessonScreen(bookmark: b, listen: true),
          lessons: (service: service, store: store, player: player),
        ),
      );
      await settle(tester);
      await tap(tester, find.text('en four'));
      player.end();
      await settle(tester);
      expect(find.text('Finished'), findsOneWidget);
      expect(h.repo.snapshot.single.status, after);
    }
  });

  testWidgets('says why there is no lesson', (tester) async {
    service.written = const Result.err(InvalidInput());
    await show(
      tester,
      makeBookmark('a', title: 'T', source: BookmarkSource.youtube),
    );
    await tap(tester, learn());
    expect(find.textContaining('any speech'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('without internet the words stay and it can be retried', (
    tester,
  ) async {
    service.spoken = const Result.err(Offline());
    await show(tester, makeBookmark('a', title: 'T'));
    await tap(tester, learn());
    await tap(tester, find.byTooltip('Play'));
    expect(find.text('en one'), findsOneWidget);
    expect(find.textContaining('need internet'), findsOneWidget);
    service.spoken = null;
    await tap(tester, find.text('Try again'));
    expect(player.isPlaying, isTrue);
  });

  testWidgets('reading costs no speech, even when the words are tapped', (
    tester,
  ) async {
    await show(tester, makeBookmark('a', title: 'T'));
    await tap(tester, learn());
    await tap(tester, find.text('en three'));
    expect(service.speaks, isEmpty);
    expect(player.isPlaying, isFalse);
    expect(find.text('Listen to this'), findsOneWidget);
  });

  testWidgets('says when the listening limit is reached', (tester) async {
    service.spoken = const Result.err(PermissionDenied());
    await show(tester, makeBookmark('a', title: 'T'));
    await tap(tester, learn());
    await tap(tester, find.byTooltip('Play'));
    expect(find.text('en one'), findsOneWidget);
    expect(find.textContaining('limit is used up'), findsOneWidget);
  });

  testWidgets('deleting a link deletes its lesson', (tester) async {
    store.lessons['a/en'] = const Lesson(
      language: LessonLanguage.en,
      parts: [LessonPart(text: 't', signature: 's')],
    );
    await show(tester, makeBookmark('a', title: 'T'));
    await tester.drag(find.byType(BookmarkCard), const Offset(-600, 0));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(h.repo.snapshot, isEmpty);
    expect(store.lessons, isEmpty);
  });

  testWidgets('no button without a service or before details load', (
    tester,
  ) async {
    await show(tester, makeBookmark('a', title: 'T'), enabled: false);
    expect(learn(), findsNothing);
    await tester.pumpWidget(const SizedBox());
    h = Harness();
    await show(tester, makeBookmark('b', status: MetadataStatus.pending));
    expect(learn(), findsNothing);
  });

  testWidgets('fits a small screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final b = makeBookmark('a', title: 'T');
    await tester.pumpWidget(
      h.app(
        LessonScreen(bookmark: b),
        lessons: (service: service, store: store, player: player),
      ),
    );
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text('en one'), findsOneWidget);
  });
}
