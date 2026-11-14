import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const _screen = BookmarkListScreen();

Finder _inCard(String title, Finder f) => find.descendant(
  of: find.ancestor(of: find.text(title), matching: find.byType(BookmarkCard)),
  matching: f,
);

Finder _nav(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

String _sectionTitle(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('section-title'))).data!;

List<String> _cardTitles(WidgetTester tester) => [
  for (final card in tester.widgetList<BookmarkCard>(find.byType(BookmarkCard)))
    card.bookmark.title ?? '',
];

Future<Harness> _seeded({bool signedIn = true}) async {
  // The soft sign-in prompt is covered by its own tests; keep it away.
  final h = Harness(
    signedIn: signedIn,
    promptState: const SignInPromptState(dismissedForever: true),
  );
  await h.repo.upsert(
    makeBookmark(
      'yt',
      title: 'Cat video',
      source: BookmarkSource.youtube,
      url: 'https://www.youtube.com/watch?v=cat',
      tags: ['cats', 'fun'],
      createdAt: epoch,
    ),
  );
  await h.repo.upsert(
    makeBookmark(
      'rd',
      title: 'Reddit thread',
      source: BookmarkSource.reddit,
      url: 'https://www.reddit.com/r/x/1',
      isFavorite: true,
      tags: ['fun'],
      createdAt: epoch.subtract(const Duration(hours: 1)),
    ),
  );
  await h.repo.upsert(
    makeBookmark(
      'web',
      title: 'Plain article',
      url: 'https://example.com/article',
      readState: BookmarkStatus.read,
      createdAt: epoch.subtract(const Duration(hours: 2)),
    ),
  );
  await h.repo.upsert(
    makeBookmark(
      'ss',
      title: 'Old newsletter',
      source: BookmarkSource.substack,
      url: 'https://a.substack.com/p/1',
      readState: BookmarkStatus.archived,
      createdAt: epoch.subtract(const Duration(days: 3)),
    ),
  );
  return h;
}

/// A tall phone, so every seeded card is built.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _pump(WidgetTester tester, Harness h, {bool phone = true}) async {
  if (phone) _phone(tester);
  await h.pump(tester, _screen);
  await tester.pumpAndSettle();
}

void main() {
  group('header and section row', () {
    testWidgets('brand once, Inbox title, item badge, sort pill', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      expect(find.text('Bookmarks'), findsOneWidget);
      // The ' / Library' path is for wide layouts only.
      expect(find.text(' / Library'), findsNothing);
      expect(find.byIcon(Icons.auto_stories), findsWidgets);
      expect(_sectionTitle(tester), 'Inbox');
      expect(find.text('3 items'), findsOneWidget);
      expect(find.text('Recent'), findsOneWidget);
      expect(_cardTitles(tester), [
        'Cat video',
        'Reddit thread',
        'Plain article',
      ]);
    });

    testWidgets('sort pill toggles the order and its label', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(find.byKey(const ValueKey('sort-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Oldest'), findsOneWidget);
      expect(_cardTitles(tester), [
        'Plain article',
        'Reddit thread',
        'Cat video',
      ]);
      await tester.tap(find.byKey(const ValueKey('sort-toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Recent'), findsOneWidget);
      expect(_cardTitles(tester).first, 'Cat video');
    });

    testWidgets('the item badge counts what the view and filters show', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      String badge() => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('unread-badge')),
              matching: find.byType(Text),
            ),
          )
          .data!;
      expect(badge(), '3 items');
      await tester.tap(find.byKey(const ValueKey('filter-chip:Reddit')));
      await tester.pumpAndSettle();
      expect(badge(), '1 item');
      await tester.tap(find.byKey(const ValueKey('filter-chip:Reddit')));
      await tester.pumpAndSettle();
      await tester.tap(_nav('Unread'));
      await tester.pumpAndSettle();
      expect(badge(), '2 items');
      await tester.tap(_nav('Archive'));
      await tester.pumpAndSettle();
      expect(badge(), '1 item');
      await tester.tap(_nav('Favorites'));
      await tester.pumpAndSettle();
      expect(badge(), '1 item');
      await tester.tap(_nav('Library'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('search-field')),
        'no-such-term',
      );
      await tester.pumpAndSettle();
      expect(badge(), '0 items');
    });

    testWidgets('wide layouts add the section path to the brand', (
      tester,
    ) async {
      final h = await _seeded();
      tester.view.physicalSize = const Size(1000, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await h.pump(tester, _screen);
      await tester.pumpAndSettle();
      expect(find.text('Bookmarks'), findsOneWidget);
      expect(find.text(' / Library'), findsOneWidget);
    });

    testWidgets('overflow menu offers both sort orders', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<HeaderMenuAction>,
          'Oldest first',
        ),
      );
      await tester.pumpAndSettle();
      expect(_cardTitles(tester).first, 'Plain article');
    });
  });

  group('filter chips', () {
    testWidgets('All plus only the sources present outside the archive', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      expect(find.byKey(const ValueKey('filter-chip:All')), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-chip:YouTube')), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-chip:Reddit')), findsOneWidget);
      expect(find.byKey(const ValueKey('filter-chip:Web')), findsOneWidget);
      // Only in the archive.
      expect(find.byKey(const ValueKey('filter-chip:Substack')), findsNothing);
      expect(find.byKey(const ValueKey('filter-chip:X')), findsNothing);
      final all = tester.widget<FilterChip>(
        find.byKey(const ValueKey('filter-chip:All')),
      );
      expect(all.selected, isTrue);
    });

    testWidgets('selecting filters; the same chip again returns to All', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(find.byKey(const ValueKey('filter-chip:Reddit')));
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), ['Reddit thread']);
      expect(
        tester
            .widget<FilterChip>(
              find.byKey(const ValueKey('filter-chip:Reddit')),
            )
            .selected,
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey('filter-chip:Reddit')));
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), hasLength(3));
      expect(
        tester
            .widget<FilterChip>(find.byKey(const ValueKey('filter-chip:All')))
            .selected,
        isTrue,
      );
    });

    testWidgets('rapid taps never trip the chip animations', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      final reddit = find.byKey(const ValueKey('filter-chip:Reddit'));
      final all = find.byKey(const ValueKey('filter-chip:All'));
      bool selected(Finder f) => tester.widget<FilterChip>(f).selected;
      // Re-selecting 'All' while its check mark is still animating out
      // (the chip animations run for 150 ms) used to assert in debug.
      for (final gap in [10, 20, 30, 50]) {
        for (var i = 0; i < 3; i++) {
          await tester.tap(reddit);
          await tester.pump(Duration(milliseconds: gap));
          expect(selected(reddit), isTrue);
          await tester.tap(reddit);
          await tester.pump(Duration(milliseconds: gap));
          expect(selected(all), isTrue);
          await tester.tap(reddit);
          await tester.pump(Duration(milliseconds: gap));
          await tester.tap(all);
          await tester.pump(Duration(milliseconds: gap));
          expect(selected(all), isTrue);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(_cardTitles(tester), hasLength(3));
    });

    testWidgets('All clears a source filter', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.ensureVisible(find.byKey(const ValueKey('filter-chip:Web')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('filter-chip:Web')));
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), ['Plain article']);
      await tester.ensureVisible(find.byKey(const ValueKey('filter-chip:All')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('filter-chip:All')));
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), hasLength(3));
    });
  });

  group('search', () {
    testWidgets('opens a focused field, filters live, clears and exits', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('search-field'));
      expect(field, findsOneWidget);
      expect(find.text('Bookmarks'), findsNothing);
      final editable = tester.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      );
      expect(editable.focusNode.hasFocus, isTrue);

      await tester.enterText(field, 'reddit');
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), ['Reddit thread']);

      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), hasLength(3));
      expect(find.byTooltip('Clear search'), findsNothing);

      await tester.enterText(field, 'cat');
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), ['Cat video']);
      await tester.tap(find.byTooltip('Close search'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('search-field')), findsNothing);
      expect(find.text('Bookmarks'), findsOneWidget);
      expect(_cardTitles(tester), hasLength(3));
    });

    testWidgets('no results offer Clear filters', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('search-field')), 'zzz');
      await tester.pumpAndSettle();
      expect(find.text('No links match'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), hasLength(3));
    });

    testWidgets('Escape exits search', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('search-field')), 'x');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('search-field')), findsNothing);
      expect(_cardTitles(tester), hasLength(3));
    });

    testWidgets('system back exits search instead of leaving', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('search-field')), findsNothing);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });
  });

  group('navigation', () {
    testWidgets('narrow: a bottom bar with the five destinations', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      for (final label in [
        'Library',
        'Unread',
        'Favorites',
        'Archive',
        'Tags',
      ]) {
        expect(_nav(label), findsOneWidget, reason: label);
      }
      final bar = tester.getRect(find.byType(NavigationBar));
      final fab = tester.getRect(find.byType(FloatingActionButton));
      expect(fab.bottom, lessThanOrEqualTo(bar.top));
      expect(fab.right, greaterThan(bar.center.dx));
    });

    testWidgets('wide: a rail on the left, no bottom bar', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final h = await _seeded();
      await _pump(tester, h, phone: false);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(tester.getRect(find.byType(NavigationRail)).left, 0);
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Favorites'),
        ),
      );
      await tester.pumpAndSettle();
      expect(_sectionTitle(tester), 'Favorites');
      expect(
        tester.getRect(find.byKey(const ValueKey('content-column'))).width,
        lessThanOrEqualTo(720),
      );
    });

    testWidgets('each tab drives the view', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(_nav('Unread'));
      await tester.pumpAndSettle();
      expect(_sectionTitle(tester), 'Unread');
      expect(_cardTitles(tester), ['Cat video', 'Reddit thread']);

      await tester.tap(_nav('Favorites'));
      await tester.pumpAndSettle();
      expect(_sectionTitle(tester), 'Favorites');
      expect(_cardTitles(tester), ['Reddit thread']);

      await tester.tap(_nav('Archive'));
      await tester.pumpAndSettle();
      expect(_sectionTitle(tester), 'Archive');
      expect(_cardTitles(tester), ['Old newsletter']);

      await tester.tap(_nav('Library'));
      await tester.pumpAndSettle();
      expect(_sectionTitle(tester), 'Inbox');
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
    });
  });

  group('tags tab', () {
    testWidgets('lists tags with counts; a tap filters the library', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(_nav('Tags'));
      await tester.pumpAndSettle();
      expect(_sectionTitle(tester), 'Tags');
      expect(find.byType(BookmarkCard), findsNothing);
      expect(find.byKey(const ValueKey('tag:fun')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tag:fun')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('tag:cats')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('tag:cats')));
      await tester.pumpAndSettle();
      expect(_sectionTitle(tester), 'Inbox');
      expect(find.text('tag: cats'), findsOneWidget);
      expect(_cardTitles(tester), ['Cat video']);

      await tester.tap(find.byTooltip('Remove tag filter'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('tag-filter-chip')), findsNothing);
      expect(_cardTitles(tester), hasLength(3));
    });

    testWidgets('empty: explains where tags come from', (tester) async {
      final h = Harness();
      await h.repo.upsert(makeBookmark('a', title: 'Untagged'));
      await _pump(tester, h);
      await tester.tap(_nav('Tags'));
      await tester.pumpAndSettle();
      expect(find.text('Tags you add to links show up here'), findsOneWidget);
    });
  });

  group('empty states per view', () {
    Future<void> showOnly(WidgetTester tester, Bookmark b, String tab) async {
      final h = Harness();
      await h.repo.upsert(b);
      await _pump(tester, h);
      await tester.tap(_nav(tab));
      await tester.pumpAndSettle();
    }

    testWidgets('unread', (tester) async {
      await showOnly(
        tester,
        makeBookmark('a', title: 'Done', readState: BookmarkStatus.read),
        'Unread',
      );
      expect(find.text("You're all caught up"), findsOneWidget);
    });

    testWidgets('favorites', (tester) async {
      await showOnly(tester, makeBookmark('a', title: 'T'), 'Favorites');
      expect(
        find.text('Tap the star on a link to keep it here'),
        findsOneWidget,
      );
    });

    testWidgets('archive', (tester) async {
      await showOnly(tester, makeBookmark('a', title: 'T'), 'Archive');
      expect(find.text('Archived links live here'), findsOneWidget);
    });

    testWidgets('library with everything archived is not the first run', (
      tester,
    ) async {
      await showOnly(
        tester,
        makeBookmark('a', title: 'T', readState: BookmarkStatus.archived),
        'Library',
      );
      expect(find.text('Save links from anywhere'), findsNothing);
      expect(find.text('Your inbox is empty'), findsOneWidget);
    });
  });

  group('card actions', () {
    testWidgets('favourite toggles through SetFavorite', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(_inCard('Cat video', find.byTooltip('Favorite')));
      await tester.pumpAndSettle();
      expect(
        h.repo.snapshot.firstWhere((b) => b.id == 'yt').isFavorite,
        isTrue,
      );
      expect(
        _inCard('Cat video', find.byTooltip('Unfavorite')),
        findsOneWidget,
      );
      await tester.tap(_inCard('Cat video', find.byTooltip('Unfavorite')));
      await tester.pumpAndSettle();
      expect(
        h.repo.snapshot.firstWhere((b) => b.id == 'yt').isFavorite,
        isFalse,
      );
    });

    testWidgets('archive moves a link to the archive; unarchive restores it '
        'as unread', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(_inCard('Plain article', find.byTooltip('Archive')));
      await tester.pumpAndSettle();
      expect(find.text('Plain article'), findsNothing);
      expect(
        h.repo.snapshot.firstWhere((b) => b.id == 'web').status,
        BookmarkStatus.archived,
      );

      await tester.tap(_nav('Archive'));
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), ['Plain article', 'Old newsletter']);
      await tester.tap(_inCard('Plain article', find.byTooltip('Unarchive')));
      await tester.pumpAndSettle();
      expect(_cardTitles(tester), ['Old newsletter']);
      expect(
        h.repo.snapshot.firstWhere((b) => b.id == 'web').status,
        BookmarkStatus.unread,
      );
    });

    testWidgets('a failed change shows the failure message', (tester) async {
      final h = await _seeded();
      h.repo.setFailure = const Offline();
      await _pump(tester, h);
      await tester.tap(_inCard('Cat video', find.byTooltip('Favorite')));
      await tester.pumpAndSettle();
      expect(find.text(failureMessage(const Offline())), findsOneWidget);
    });

    testWidgets('share hands the link to the sharer', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(_inCard('Cat video', find.byTooltip('Share')));
      await tester.pumpAndSettle();
      expect(h.sharer.shared, [
        Uri.parse('https://www.youtube.com/watch?v=cat'),
      ]);
    });

    testWidgets('menu: copy link writes the clipboard and confirms', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(
        _inCard('Reddit thread', find.byTooltip('Link options')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copy link'));
      await tester.pumpAndSettle();
      expect(h.clipboardWriter.written, ['https://www.reddit.com/r/x/1']);
      expect(find.text('Link copied'), findsOneWidget);
    });

    testWidgets('menu: open link opens externally and marks it read', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(_inCard('Cat video', find.byTooltip('Link options')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open link'));
      await tester.pumpAndSettle();
      expect(h.opener.opened, [
        Uri.parse('https://www.youtube.com/watch?v=cat'),
      ]);
      expect(
        h.repo.snapshot.firstWhere((b) => b.id == 'yt').status,
        BookmarkStatus.read,
      );
      // Read links stay in the library; Unread loses the opened one.
      expect(find.text('3 items'), findsOneWidget);
      await tester.tap(_nav('Unread'));
      await tester.pumpAndSettle();
      expect(find.text('1 item'), findsOneWidget);
    });

    testWidgets('menu: favorite and archive entries act like the buttons', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(_inCard('Cat video', find.byTooltip('Link options')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(PopupMenuItem<CardAction>),
          matching: find.text('Favorite'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        h.repo.snapshot.firstWhere((b) => b.id == 'yt').isFavorite,
        isTrue,
      );

      await tester.tap(_inCard('Cat video', find.byTooltip('Link options')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(PopupMenuItem<CardAction>),
          matching: find.text('Archive'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        h.repo.snapshot.firstWhere((b) => b.id == 'yt').status,
        BookmarkStatus.archived,
      );
    });

    testWidgets('menu: delete removes with Undo', (tester) async {
      final h = await _seeded();
      await _pump(tester, h);
      await tester.tap(_inCard('Cat video', find.byTooltip('Link options')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Cat video'), findsNothing);
      expect(find.text('Removed'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Cat video'), findsOneWidget);
    });
  });

  group('swipe to delete', () {
    testWidgets('reveals the delete track, then a snackbar naming the link', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      final card = find.ancestor(
        of: find.text('Cat video'),
        matching: find.byType(Dismissible),
      );
      final gesture = await tester.startGesture(tester.getCenter(card));
      await gesture.moveBy(const Offset(-40, 0));
      await gesture.moveBy(const Offset(-150, 0));
      await tester.pump();
      expect(find.text('Delete'), findsOneWidget);
      expect(find.byIcon(Icons.delete), findsOneWidget);
      await gesture.moveBy(const Offset(-600, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      expect(find.text('Cat video'), findsNothing);
      expect(find.text('Removed'), findsOneWidget);
      expect(find.text(' · Cat video'), findsOneWidget);
      expect(find.byIcon(Icons.delete_sweep), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.text('Cat video'), findsOneWidget);
      expect(h.repo.snapshot, hasLength(4));
    });
  });

  group('account', () {
    testWidgets('guest avatar asks to sign in; overflow keeps sync entry', (
      tester,
    ) async {
      final h = await _seeded(signedIn: false);
      await _pump(tester, h);
      await tester.tap(find.byTooltip('Sign in'));
      await tester.pumpAndSettle();
      expect(h.signInRequests, 1);
      expect(find.byTooltip('Account'), findsNothing);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Sync across devices'), findsOneWidget);
      expect(find.text('Sign out'), findsNothing);
    });

    testWidgets('signed-in avatar menu shows the account and signs out', (
      tester,
    ) async {
      final h = await _seeded();
      await _pump(tester, h);
      expect(find.byTooltip('Sign in'), findsNothing);
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      expect(find.text('reader@example.com'), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(h.auth.signOutCalls, 1);
    });

    testWidgets('signed-in avatar menu goes through the unsynced dialog', (
      tester,
    ) async {
      final h = await _seeded();
      h.queue.entries.add(
        PendingShare(
          url: 'https://x.com/1',
          savedFrom: SavedFrom.share,
          queuedAt: epoch,
          uid: Harness.uid,
        ),
      );
      await _pump(tester, h);
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.text('Unsynced links'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(h.auth.signOutCalls, 0);
    });
  });

  group('accessibility and themes', () {
    testWidgets('every tap target is at least 48dp and labelled', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final h = await _seeded();
      await _pump(tester, h);
      for (final tooltip in ['Search', 'More options', 'Account']) {
        final size = tester.getSize(find.byTooltip(tooltip));
        expect(size.width, greaterThanOrEqualTo(48), reason: tooltip);
        expect(size.height, greaterThanOrEqualTo(48), reason: tooltip);
      }
      expect(
        tester.getSize(find.byKey(const ValueKey('sort-toggle'))).height,
        greaterThanOrEqualTo(48),
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      semantics.dispose();
    });

    testWidgets('dark theme smoke: list, tags and search', (tester) async {
      final h = await _seeded();
      _phone(tester);
      await tester.pumpWidget(
        h.app(
          _screen,
          theme: ThemeData.dark(useMaterial3: true)
              .copyWith(extensions: const [BookmarkPalette.dark]),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BookmarkCard), findsNWidgets(3));
      await tester.tap(_nav('Tags'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('pending cards render inside the list with the host', (
    tester,
  ) async {
    final h = Harness();
    await h.repo.upsert(
      makeBookmark(
        'p',
        url: 'https://slow.example.com/x',
        status: MetadataStatus.pending,
      ),
    );
    await h.pump(tester, _screen);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Fetching details…'), findsOneWidget);
    expect(find.text('slow.example.com'), findsOneWidget);
  });
}
