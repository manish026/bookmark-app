import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  final h = Harness();
  late List<CardAction> actions;

  setUp(() => actions = []);

  Future<void> show(
    WidgetTester tester,
    Bookmark b, {
    ThemeData? theme,
    bool accent = false,
    VoidCallback? onTap,
    bool reduceMotion = false,
  }) async {
    await tester.pumpWidget(
      h.app(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(
            body: SingleChildScrollView(
              child: BookmarkCard(
                bookmark: b,
                now: epoch,
                accentSubtitle: accent,
                onTap: onTap ?? () {},
                onAction: actions.add,
              ),
            ),
          ),
        ),
        theme: theme,
      ),
    );
  }

  group('complete card', () {
    testWidgets('title, site line, source chip, relative date, image', (
      tester,
    ) async {
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'Great post',
          description: 'About things',
          imageUrl: 'https://img.example.com/x.png',
          siteName: 'Example',
          createdAt: epoch.subtract(const Duration(hours: 3)),
        ),
      );
      expect(find.text('Great post'), findsOneWidget);
      expect(find.text('Example'), findsOneWidget);
      expect(find.text('Web'), findsOneWidget);
      expect(find.text('3 hours ago'), findsOneWidget);
      expect(find.byIcon(Icons.schedule), findsOneWidget);
      expect(
        find.byKey(const ValueKey('img:https://img.example.com/x.png')),
        findsOneWidget,
      );
      // The design shows no description, durations or counts.
      expect(find.text('About things'), findsNothing);
      expect(find.text('Fetching details…'), findsNothing);
      final title = tester.widget<Text>(find.text('Great post'));
      expect(title.maxLines, 2);
      expect(title.style?.fontFamily, bookmarkHeadlineFamily);
      expect(title.style?.fontWeight, FontWeight.w600);
      expect(title.style?.fontSize, 17);
      expect(title.style?.fontStyle, FontStyle.normal);
      final site = tester.widget<Text>(find.text('Example'));
      expect(site.maxLines, 1);
      expect(site.style?.fontFamily, bookmarkSansFamily);
      expect(site.style?.fontSize, 13);
      expect(site.style?.fontStyle, FontStyle.normal);
    });

    testWidgets('site line falls back to the host; accent colour on request', (
      tester,
    ) async {
      await show(
        tester,
        makeBookmark('a', title: 'T', url: 'https://blog.example.org/p'),
        accent: true,
      );
      final site = tester.widget<Text>(find.text('blog.example.org'));
      expect(site.style?.color, BookmarkPalette.light.accentText);
    });

    testWidgets('failed and partial metadata fall back to the host as title', (
      tester,
    ) async {
      for (final status in [MetadataStatus.failed, MetadataStatus.partial]) {
        await show(
          tester,
          makeBookmark(
            'a',
            url: 'https://www.youtube.com/watch?v=1',
            source: BookmarkSource.youtube,
            status: status,
          ),
        );
        // The title falls back to the host; the site line does not repeat it.
        expect(find.text('www.youtube.com'), findsOneWidget);
        expect(find.text('YouTube'), findsOneWidget);
        expect(find.byKey(const ValueKey('pending-card')), findsNothing);
      }
    });

    testWidgets('up to 3 tag chips, then +N', (tester) async {
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'T',
          tags: ['one', 'two', 'three', 'four', 'five'],
        ),
      );
      expect(find.text('#one'), findsOneWidget);
      expect(find.text('#two'), findsOneWidget);
      expect(find.text('#three'), findsOneWidget);
      expect(find.text('#four'), findsNothing);
      expect(find.text('+2'), findsOneWidget);
    });

    testWidgets('no tags, no tag chips', (tester) async {
      await show(tester, makeBookmark('a', title: 'T'));
      expect(find.textContaining('#'), findsNothing);
    });
  });

  group('per source', () {
    for (final source in BookmarkSource.values) {
      testWidgets('${source.name}: chip label and icon, tinted tile without '
          'an image', (tester) async {
        await show(tester, makeBookmark('a', title: 'T', source: source));
        expect(find.text(sourceLabel(source)), findsOneWidget);
        final tile = find.byKey(const ValueKey('source-tile'));
        expect(tile, findsOneWidget);
        expect(
          tester.widget<ColoredBox>(tile).color,
          BookmarkPalette.light.sourceChip(source).background,
        );
        // Chip icon + tile icon.
        expect(find.byIcon(sourceIcon(source)), findsNWidgets(2));
      });
    }

    test('icons follow the design and differ per source', () {
      expect(sourceIcon(BookmarkSource.youtube), Icons.play_circle);
      expect(sourceIcon(BookmarkSource.reddit), Icons.forum);
      expect(sourceIcon(BookmarkSource.substack), Icons.auto_stories);
      expect(sourceIcon(BookmarkSource.web), Icons.language);
      expect(BookmarkSource.values.map(sourceIcon).toSet(), hasLength(6));
    });

    testWidgets('YouTube image gets the play overlay', (tester) async {
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'T',
          source: BookmarkSource.youtube,
          imageUrl: 'https://i.ytimg.com/a.jpg',
        ),
      );
      expect(find.byKey(const ValueKey('play-overlay')), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow), findsOneWidget);
      expect(find.byKey(const ValueKey('read-overlay')), findsNothing);
    });

    testWidgets('Substack image gets the reading overlay', (tester) async {
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'T',
          source: BookmarkSource.substack,
          imageUrl: 'https://substackcdn.com/a.jpg',
        ),
      );
      expect(find.byKey(const ValueKey('read-overlay')), findsOneWidget);
      expect(find.byIcon(Icons.menu_book), findsOneWidget);
      expect(find.byKey(const ValueKey('play-overlay')), findsNothing);
    });

    testWidgets('web image has no overlay', (tester) async {
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'T',
          imageUrl: 'https://cdn.example.com/a.jpg',
        ),
      );
      expect(find.byKey(const ValueKey('play-overlay')), findsNothing);
      expect(find.byKey(const ValueKey('read-overlay')), findsNothing);
    });
  });

  group('pending', () {
    testWidgets('shows the fetching treatment and the host, not a title', (
      tester,
    ) async {
      await show(
        tester,
        makeBookmark(
          'a',
          url: 'https://news.example.net/story',
          title: 'Not yet',
          status: MetadataStatus.pending,
        ),
      );
      expect(find.byKey(const ValueKey('pending-card')), findsOneWidget);
      expect(find.text('Fetching details…'), findsOneWidget);
      expect(find.byIcon(Icons.sync), findsOneWidget);
      expect(find.text('news.example.net'), findsOneWidget);
      expect(find.text('Not yet'), findsNothing);
      expect(find.text('Just now'), findsOneWidget);
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('reduced motion stops the animation', (tester) async {
      await show(
        tester,
        makeBookmark('a', status: MetadataStatus.pending),
        reduceMotion: true,
      );
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('actions', () {
    testWidgets('favourite, archive and share buttons report their action', (
      tester,
    ) async {
      await show(tester, makeBookmark('a', title: 'T'));
      await tester.tap(find.byTooltip('Favorite'));
      await tester.tap(find.byTooltip('Archive'));
      await tester.tap(find.byTooltip('Share'));
      expect(actions, [
        CardAction.toggleFavorite,
        CardAction.toggleArchive,
        CardAction.share,
      ]);
    });

    testWidgets('a favourite shows a filled, selected star', (tester) async {
      await show(tester, makeBookmark('a', title: 'T', isFavorite: true));
      expect(find.byTooltip('Unfavorite'), findsOneWidget);
      final star = tester.widget<Icon>(find.byIcon(Icons.star));
      // The palette's favourite colour (the primary role of the app theme).
      expect(star.color, BookmarkPalette.light.favorite);
      final button = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.star),
          matching: find.byType(IconButton),
        ),
      );
      expect(button.isSelected, isTrue);
    });

    testWidgets('an archived link offers Unarchive', (tester) async {
      await show(
        tester,
        makeBookmark('a', title: 'T', readState: BookmarkStatus.archived),
      );
      expect(find.byTooltip('Unarchive'), findsOneWidget);
      expect(find.byIcon(Icons.unarchive), findsOneWidget);
      expect(find.byTooltip('Archive'), findsNothing);
    });

    testWidgets('menu lists every action and reports the choice', (
      tester,
    ) async {
      await show(tester, makeBookmark('a', title: 'T'));
      await tester.tap(find.byTooltip('Link options'));
      await tester.pumpAndSettle();
      for (final label in [
        'Open link',
        'Edit tags',
        'Copy link',
        'Favorite',
        'Archive',
        'Delete',
      ]) {
        expect(
          find.descendant(
            of: find.byType(PopupMenuItem<CardAction>),
            matching: find.text(label),
          ),
          findsOneWidget,
          reason: label,
        );
      }
      await tester.tap(find.text('Edit tags'));
      await tester.pumpAndSettle();
      expect(actions, [CardAction.editTags]);
    });

    testWidgets('menu of an archived favourite offers the reverse actions', (
      tester,
    ) async {
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'T',
          isFavorite: true,
          readState: BookmarkStatus.archived,
        ),
      );
      await tester.tap(find.byTooltip('Link options'));
      await tester.pumpAndSettle();
      final menu = find.byType(PopupMenuItem<CardAction>);
      expect(
        find.descendant(of: menu, matching: find.text('Unfavorite')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: menu, matching: find.text('Unarchive')),
        findsOneWidget,
      );
    });

    testWidgets('tapping the body calls onTap, not an action', (tester) async {
      var taps = 0;
      await show(tester, makeBookmark('a', title: 'Body'), onTap: () => taps++);
      await tester.tap(find.text('Body'));
      expect(taps, 1);
      expect(actions, isEmpty);
    });
  });

  group('accessibility', () {
    testWidgets('every icon button has a 48dp target and a label', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await show(tester, makeBookmark('a', title: 'T'));
      for (final tooltip in ['Favorite', 'Archive', 'Share', 'Link options']) {
        final size = tester.getSize(
          find
              .ancestor(
                of: find.byTooltip(tooltip),
                matching: find.byWidgetPredicate(
                  (w) => w is IconButton || w is PopupMenuButton<CardAction>,
                ),
              )
              .first,
        );
        expect(size.width, greaterThanOrEqualTo(48), reason: tooltip);
        expect(size.height, greaterThanOrEqualTo(48), reason: tooltip);
        final data = tester
            .getSemantics(find.byTooltip(tooltip))
            .getSemanticsData();
        expect(
          '${data.tooltip}${data.label}',
          contains(tooltip),
          reason: tooltip,
        );
      }
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      semantics.dispose();
    });

    testWidgets('the body is one button announcing title, site and date', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await show(
        tester,
        makeBookmark(
          'a',
          title: 'Readable',
          siteName: 'Site',
          createdAt: epoch.subtract(const Duration(days: 1)),
        ),
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Open Readable, Site, saved ')),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  testWidgets('dark theme renders every variant without error', (tester) async {
    for (final b in [
      makeBookmark('a', title: 'T', tags: ['x'], isFavorite: true),
      makeBookmark('b', status: MetadataStatus.pending),
      makeBookmark(
        'c',
        title: 'T',
        source: BookmarkSource.youtube,
        imageUrl: 'https://i.ytimg.com/a.jpg',
      ),
    ]) {
      await show(tester, b, theme: ThemeData.dark(useMaterial3: true));
      expect(tester.takeException(), isNull);
    }
  });
}
