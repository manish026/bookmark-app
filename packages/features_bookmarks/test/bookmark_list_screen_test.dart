import 'dart:async';

import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:bookmarks_domain/testing.dart';
import 'package:core/core.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

class _NeverRepo extends InMemoryBookmarkRepository {
  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) =>
      StreamController<List<Bookmark>>().stream;
}

class _FlakyRepo extends InMemoryBookmarkRepository {
  bool fail = true;

  @override
  Stream<List<Bookmark>> watchBookmarks({int limit = 50}) => fail
      ? Stream.error(StateError('boom'))
      : super.watchBookmarks(limit: limit);
}

void main() {
  const screen = BookmarkListScreen();

  group('states', () {
    testWidgets('loading shows progress', (tester) async {
      final h = Harness(repo: _NeverRepo());
      await tester.pumpWidget(h.app(screen));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('empty state', (tester) async {
      final h = Harness();
      await h.pump(tester, screen);
      expect(find.text('Save links from anywhere'), findsOneWidget);
      expect(find.text('Open any app'), findsOneWidget);
      expect(find.text('Tap Share'), findsOneWidget);
      expect(find.text('Pick Bookmarks'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Paste a link'), findsOneWidget);
      expect(find.text('Add'), findsOneWidget);
    });

    testWidgets('paste a link opens the add sheet prefilled from clipboard', (
      tester,
    ) async {
      final h = Harness();
      h.clipboard.text = 'https://example.com/from-clipboard';
      await h.pump(tester, screen);
      await tester.tap(find.text('Paste a link'));
      await tester.pumpAndSettle();
      expect(find.byType(AddBookmarkSheet), findsOneWidget);
      expect(find.text('https://example.com/from-clipboard'), findsOneWidget);
    });

    testWidgets('paste a link leaves the field empty for non-URL text', (
      tester,
    ) async {
      final h = Harness();
      h.clipboard.text = 'just some words';
      await h.pump(tester, screen);
      await tester.tap(find.text('Paste a link'));
      await tester.pumpAndSettle();
      expect(find.byType(AddBookmarkSheet), findsOneWidget);
      expect(find.text('just some words'), findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );
    });

    testWidgets('empty state fits a small phone without overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await Harness().pump(tester, screen);
      expect(tester.takeException(), isNull);
      expect(find.text('Paste a link'), findsOneWidget);
    });

    testWidgets('error state with retry', (tester) async {
      final repo = _FlakyRepo();
      final h = Harness(repo: repo);
      await h.repo.upsert(makeBookmark('a', title: 'Back again'));
      await h.pump(tester, screen);
      expect(find.text('Retry'), findsOneWidget);
      repo.fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Back again'), findsOneWidget);
    });

    testWidgets('data shows cards newest first', (tester) async {
      final h = Harness();
      await h.repo.upsert(makeBookmark('a', title: 'Old', createdAt: epoch));
      await h.repo.upsert(
        makeBookmark(
          'b',
          title: 'New',
          createdAt: epoch.add(const Duration(minutes: 1)),
        ),
      );
      await h.pump(tester, screen);
      expect(find.byType(BookmarkCard), findsNWidgets(2));
      expect(
        tester.getTopLeft(find.text('New')).dy,
        lessThan(tester.getTopLeft(find.text('Old')).dy),
      );
    });

    testWidgets('load more appears when the page is full and grows limit', (
      tester,
    ) async {
      final h = Harness();
      for (var i = 0; i < 50; i++) {
        await h.repo.upsert(
          makeBookmark(
            'b$i',
            title: 'Item $i',
            createdAt: epoch.subtract(Duration(minutes: i)),
          ),
        );
      }
      await h.repo.upsert(
        makeBookmark(
          'older',
          title: 'Older one',
          createdAt: epoch.subtract(const Duration(days: 2)),
        ),
      );
      await h.pump(tester, screen);
      await tester.scrollUntilVisible(
        find.text('Load more'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('Load more'));
      await tester.pump();
      await tester.tap(find.text('Load more'));
      await tester.pump();
      await tester.pump();
      await tester.scrollUntilVisible(
        find.text('Older one'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Older one'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
    });

    testWidgets('wide screens use a centred column of at most 720', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1600, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final h = Harness();
      await h.repo.upsert(makeBookmark('a', title: 'Wide'));
      await h.pump(tester, screen);
      final card = tester.getRect(find.byType(BookmarkCard));
      expect(card.width, lessThanOrEqualTo(720));
      // Centred in the area right of the navigation rail.
      final left = tester.getRect(find.byType(VerticalDivider)).right;
      expect(card.center.dx, closeTo((left + 1600) / 2, 1));
    });
  });

  group('interactions', () {
    testWidgets('tap opens url externally', (tester) async {
      final h = Harness();
      await h.repo.upsert(makeBookmark('a', title: 'Open me'));
      await h.pump(tester, screen);
      await tester.tap(find.text('Open me'));
      await tester.pump();
      expect(h.opener.opened, [Uri.parse('https://example.com/a')]);
    });

    testWidgets('open failure shows a snack bar', (tester) async {
      final h = Harness()..opener.result = false;
      await h.repo.upsert(makeBookmark('a', title: 'Open me'));
      await h.pump(tester, screen);
      await tester.tap(find.text('Open me'));
      await tester.pump();
      await tester.pump();
      expect(find.text("Couldn't open that link"), findsOneWidget);
    });

    testWidgets('swipe deletes, shows Removed, Undo restores', (tester) async {
      final h = Harness();
      await h.repo.upsert(makeBookmark('a', title: 'Doomed'));
      await h.pump(tester, screen);
      await tester.drag(find.byType(Dismissible), const Offset(-800, 0));
      await tester.pumpAndSettle();
      expect(h.repo.snapshot, isEmpty);
      expect(find.text('Doomed'), findsNothing);
      expect(find.text('Removed'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(h.repo.snapshot.map((b) => b.id), ['a']);
      expect(find.text('Doomed'), findsOneWidget);
    });

    testWidgets('failed delete brings the card back with a message', (
      tester,
    ) async {
      final h = Harness();
      h.repo.deleteFailure = const Offline();
      await h.repo.upsert(makeBookmark('a', title: 'Stays'));
      await h.pump(tester, screen);
      await tester.drag(find.byType(Dismissible), const Offset(-800, 0));
      await tester.pumpAndSettle();
      expect(find.text('Stays'), findsOneWidget);
      expect(find.text(failureMessage(const Offline())), findsOneWidget);
    });
  });

  group('sign out', () {
    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
    }

    PendingShare unsynced() => PendingShare(
      url: 'https://x.com/1',
      savedFrom: SavedFrom.share,
      queuedAt: epoch,
      uid: Harness.uid,
    );

    testWidgets('signs out directly when nothing is unsynced', (tester) async {
      final h = Harness();
      await h.pump(tester, screen);
      await openMenu(tester);
      expect(h.auth.signOutCalls, 1);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('confirmation dialog: cancel keeps the session', (
      tester,
    ) async {
      final h = Harness();
      h.queue.entries.add(unsynced());
      await h.pump(tester, screen);
      await openMenu(tester);
      expect(
        find.text(
          "1 change hasn't synced yet. Sign out anyway? "
          'It will sync next time you sign in as this account. '
          'Your synced links stay in your account. Sign in again to see them.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(h.auth.signOutCalls, 0);
    });

    testWidgets('confirmation dialog: sign out anyway forces', (tester) async {
      final h = Harness();
      h.queue.entries
        ..add(unsynced())
        ..add(unsynced());
      await h.pump(tester, screen);
      await openMenu(tester);
      expect(
        find.textContaining("2 changes haven't synced yet"),
        findsOneWidget,
      );
      await tester.tap(find.text('Sign out anyway'));
      await tester.pumpAndSettle();
      expect(h.auth.signOutCalls, 1);
    });

    testWidgets('confirmation dialog: an unknown count is not shown as 0', (
      tester,
    ) async {
      final h = Harness();
      // Writes could not be flushed and cannot be listed.
      h.repo.waitForPendingWritesFailure = const Offline();
      await h.pump(tester, screen);
      await openMenu(tester);
      expect(
        find.text(
          'Some changes may not have synced yet. Sign out anyway? '
          'They will sync next time you sign in as this account. '
          'Your synced links stay in your account. Sign in again to see them.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('0 changes'), findsNothing);
    });

    testWidgets('signed in: no sync entry in the menu', (tester) async {
      final h = Harness();
      await h.pump(tester, screen);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Sign out'), findsOneWidget);
      expect(find.text('Sync across devices'), findsNothing);
    });

    testWidgets('guest: sync entry requests sign-in, no sign out', (
      tester,
    ) async {
      final h = Harness(signedIn: false);
      await h.pump(tester, screen);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      expect(find.text('Sign out'), findsNothing);
      await tester.tap(find.text('Sync across devices'));
      await tester.pumpAndSettle();
      expect(h.signInRequests, 1);
      expect(h.auth.signOutCalls, 0);
    });

    testWidgets('errors show a snack bar', (tester) async {
      final h = Harness();
      h.auth.signOutResult = const Err(Unknown());
      await h.pump(tester, screen);
      await openMenu(tester);
      expect(find.text(failureMessage(const Unknown())), findsOneWidget);
    });
  });

  group('add sheet', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
    }

    Future<void> submit(WidgetTester tester, String url) async {
      await tester.enterText(find.byType(TextField), url);
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
    }

    testWidgets('success saves and closes', (tester) async {
      final h = Harness();
      h.fetcher.script(
        'https://example.com/ok',
        const Result.ok(Metadata(title: 'Fetched')),
      );
      await h.pump(tester, screen);
      await openSheet(tester);
      await submit(tester, 'https://example.com/ok');
      expect(find.byType(AddBookmarkSheet), findsNothing);
      expect(find.text('Fetched'), findsOneWidget);
      expect(h.repo.snapshot.single.savedFrom, SavedFrom.add);
    });

    testWidgets('invalid shows inline error and stays open', (tester) async {
      final h = Harness();
      await h.pump(tester, screen);
      await openSheet(tester);
      await submit(tester, 'nope');
      expect(find.text("That doesn't look like a web link"), findsOneWidget);
      expect(find.byType(AddBookmarkSheet), findsOneWidget);
      expect(h.repo.snapshot, isEmpty);
    });

    testWidgets('offline shows the offline message and stays open', (
      tester,
    ) async {
      final h = Harness();
      h.repo.upsertFailure = const Offline();
      await h.pump(tester, screen);
      await openSheet(tester);
      await submit(tester, 'https://example.com/a');
      expect(find.text(failureMessage(const Offline())), findsOneWidget);
      expect(find.byType(AddBookmarkSheet), findsOneWidget);
    });

    testWidgets('duplicate keeps one bookmark and still closes', (
      tester,
    ) async {
      final h = Harness();
      await h.pump(tester, screen);
      await openSheet(tester);
      await submit(tester, 'https://example.com/dup');
      await openSheet(tester);
      await submit(tester, 'https://example.com/dup/');
      expect(find.byType(AddBookmarkSheet), findsNothing);
      expect(h.repo.snapshot, hasLength(1));
    });

    testWidgets('paste button fills the field from the clipboard', (
      tester,
    ) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async => call.method == 'Clipboard.getData'
            ? <String, Object?>{'text': 'https://example.com/pasted'}
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      final h = Harness();
      await h.pump(tester, screen);
      await openSheet(tester);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Paste'));
      await tester.pumpAndSettle();
      expect(find.text('https://example.com/pasted'), findsOneWidget);
    });
  });
}
