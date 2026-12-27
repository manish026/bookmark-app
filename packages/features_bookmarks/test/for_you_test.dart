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
  late FakeLessonService lessons;
  late FakeTopicService service;
  late InMemoryTopicStore store;
  late InMemoryLessonStore pieces;
  late FakeLessonPlayer player;
  setUp(() {
    h = Harness();
    lessons = FakeLessonService();
    service = FakeTopicService();
    store = InMemoryTopicStore();
    pieces = InMemoryLessonStore();
    player = FakeLessonPlayer();
  });

  Bookmark link(String id, int minute, {BookmarkSource? source}) =>
      makeBookmark(
        id,
        title: 'Title $id',
        source: source ?? BookmarkSource.web,
        createdAt: epoch.add(Duration(minutes: minute)),
      );

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(topicDelay);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> show(WidgetTester tester, List<Bookmark> links) async {
    for (final l in links) {
      await h.repo.upsert(l);
    }
    await tester.pumpWidget(
      h.app(
        const BookmarkListScreen(),
        lessons: (service: lessons, store: pieces, player: player),
        topics: (service: service, store: store),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.tap(what);
    await settle(tester);
  }

  final two = [('a', 1, BookmarkSource.youtube), ('b', 0, BookmarkSource.web)];
  List<Bookmark> pair() => [
    for (final (id, at, source) in two) link(id, at, source: source),
  ];

  testWidgets('shows a card without making anything', (tester) async {
    await show(tester, pair());
    expect(find.text('For you'), findsOneWidget);
    expect(find.text('Maize'), findsOneWidget);
    expect(find.text('From 1 page and 1 video'), findsOneWidget);
    expect(find.textContaining('Save 2 or more links'), findsNothing);
    expect(service.read, isEmpty);
    expect(service.pieces, isEmpty);
  });

  testWidgets('one link makes a hint, no card and no request', (tester) async {
    await show(tester, [link('a', 0)]);
    expect(find.textContaining('Save 2 or more links'), findsOneWidget);
    expect(find.text('Read'), findsNothing);
    expect(service.grouped, isEmpty);
  });

  testWidgets('groups again only for links it has not seen', (tester) async {
    await show(tester, pair());
    expect(service.grouped, hasLength(1));
    await h.repo.setStatus('a', BookmarkStatus.read);
    await settle(tester);
    expect(service.grouped, hasLength(1));
    await h.repo.upsert(link('c', 2));
    await settle(tester);
    expect(service.grouped.last, ['c', 'a', 'b']);
  });

  testWidgets('a card goes when only one of its links is left', (tester) async {
    await show(tester, pair());
    await h.repo.delete('a');
    await settle(tester);
    expect(find.textContaining('Save 2 or more links'), findsOneWidget);
    expect(find.text('Read'), findsNothing);
  });

  testWidgets('Read shows the piece and makes no speech', (tester) async {
    await show(tester, pair());
    await tap(tester, find.text('Read'));
    expect(find.text('All about maize'), findsOneWidget);
    expect(find.text('About a'), findsOneWidget);
    expect(find.text('References'), findsOneWidget);
    expect(find.text('Listen to this'), findsOneWidget);
    expect(lessons.speaks, isEmpty);
    expect(player.isPlaying, isFalse);
    await tap(tester, find.byTooltip('Play'));
    expect(player.isPlaying, isTrue);
    expect(lessons.speaks.first, 'text a');
  });

  testWidgets('Listen speaks at once, from the stored piece', (tester) async {
    await show(tester, pair());
    await tap(tester, find.text('Read'));
    await tester.pageBack();
    await settle(tester);
    await tap(tester, find.text('Listen'));
    expect(player.isPlaying, isTrue);
    expect(service.pieces, hasLength(1));
  });

  testWidgets('references open the bookmarks', (tester) async {
    await show(tester, pair());
    await tap(tester, find.text('Read'));
    await tap(tester, find.widgetWithText(TextButton, '[2]'));
    await tap(tester, find.widgetWithText(ListTile, 'Title a'));
    expect(h.opener.opened, [
      Uri.parse('https://example.com/b'),
      Uri.parse('https://example.com/a'),
    ]);
  });

  testWidgets('offers new links and uses them only when asked', (tester) async {
    await show(tester, pair());
    await tap(tester, find.text('Read'));
    expect(find.textContaining('Update with'), findsNothing);
    await tester.pageBack();
    await h.repo.upsert(link('c', 2));
    await settle(tester);
    await settle(tester);
    await tap(tester, find.text('Read'));
    expect(service.pieces, hasLength(1));
    await tap(tester, find.text('Update with 1 new link'));
    expect(service.pieces.last, ['c', 'a', 'b']);
    expect(service.read, ['a', 'b', 'c']);
    expect(find.textContaining('Update with'), findsNothing);
  });

  testWidgets('a piece saved from other links is not shown', (tester) async {
    await show(tester, pair());
    await tap(tester, find.text('Read'));
    final id = pieces.lessons.keys.single;
    final saved = pieces.lessons[id]!;
    await tester.pageBack();
    await settle(tester);
    pieces.lessons[id] = saved.withSources([
      for (final other in ['a', 'y', 'z'])
        LessonSource.of(link(other, 0), used: true),
    ]);
    await tap(tester, find.text('Read'));
    expect(service.pieces, hasLength(2));
    expect(find.text('Title y'), findsNothing);
    expect(pieces.lessons[id]!.sources.map((s) => s.id), ['a', 'b']);
  });

  testWidgets('says what was left out, and when too little is left', (
    tester,
  ) async {
    service.unreadable['c'] = const InvalidInput('private');
    await show(tester, [...pair(), link('c', 2)]);
    await tap(tester, find.text('Read'));
    expect(find.textContaining('from 2 of your links'), findsOneWidget);
    expect(find.text("Left out: couldn't be read"), findsOneWidget);
    // It was offered already; it is not a new link.
    expect(find.textContaining('Update with'), findsNothing);
  });

  testWidgets('explains when the links cannot be read', (tester) async {
    service.unreadable['a'] = const InvalidInput('private');
    await show(tester, pair());
    await tap(tester, find.text('Read'));
    expect(find.textContaining("Couldn't read enough"), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  testWidgets('finishing marks the links used as read', (tester) async {
    await show(tester, pair());
    await tap(tester, find.text('Listen'));
    player.end();
    await settle(tester);
    player.end();
    await settle(tester);
    final read = (await tester.runAsync(
      () => h.repo.watchBookmarks(limit: 9).first,
    ))!;
    expect(read.every((b) => b.status == BookmarkStatus.read), isTrue);
  });
}
