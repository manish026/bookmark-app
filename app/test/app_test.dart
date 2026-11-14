import 'package:bookmark_app/app.dart';
import 'package:bookmark_app/di/signed_in_scope.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_auth/features_auth.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const _banner = 'Sign in to save your link';

void main() {
  late Harness h;

  tearDown(() => h.dispose());

  group('auth gate', () {
    testWidgets('unknown shows the splash, then follows every auth change', (
      tester,
    ) async {
      h = Harness(initialState: const AuthUnknown());
      await h.pumpApp(tester);

      expect(find.byKey(const ValueKey('splash')), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      expect(find.byType(BookmarkListScreen), findsNothing);

      h.auth.emit(const SignedOut());
      await h.settle(tester);
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('splash')), findsNothing);

      h.auth.emit(Harness.signedIn);
      await h.settle(tester);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);

      h.auth.emit(const SignedOut());
      await h.settle(tester);
      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.byType(BookmarkListScreen), findsNothing);
    });

    testWidgets('signing out and back in again shows a working list', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);
      expect(find.byType(BookmarkListScreen), findsOneWidget);

      h.auth.emit(const SignedOut());
      await h.settle(tester);
      expect(find.byType(SignInScreen), findsOneWidget);

      h.auth.emit(Harness.signedIn);
      await h.settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);

      h.auth.emit(const SignedOut());
      await h.settle(tester);
      h.auth.emit(Harness.signedIn);
      await h.settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });

    testWidgets(
      'signing back in while the signed-out list is still animating away '
      'does not duplicate the shell navigator',
      (tester) async {
        // Real devices: the user (or a fast emulator sign-in) signs in again
        // before the old list page's exit transition has finished, so the
        // old shell page is still mounted when the new one is built.
        h = Harness(initialState: Harness.signedIn);
        await h.pumpApp(tester);
        expect(find.byType(BookmarkListScreen), findsOneWidget);

        h.auth.emit(const SignedOut());
        for (
          var i = 0;
          i < 10 && find.byType(SignInScreen).evaluate().isEmpty;
          i++
        ) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.byType(SignInScreen), findsOneWidget);
        expect(
          find.byType(SignedInScope, skipOffstage: false),
          findsOneWidget,
          reason: 'old page must still be mid-transition for this test',
        );

        h.auth.emit(Harness.signedIn);
        await h.settle(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(BookmarkListScreen), findsOneWidget);
        expect(find.byType(SignInScreen), findsNothing);
      },
    );

    testWidgets('signed in at launch goes straight to the list', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(h.factoryCalls, ['test-uid']);
    });

    testWidgets('signing in from the sign-in screen opens the list', (
      tester,
    ) async {
      h = Harness();
      await h.pumpApp(tester);

      await tester.tap(find.text('Continue with Google'));
      await h.settle(tester);

      expect(h.auth.signInCalls, 1);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });

    test('redirect table', () {
      expect(authRedirect(const AuthUnknown(), '/'), '/splash');
      expect(authRedirect(const AuthUnknown(), '/splash'), isNull);
      expect(authRedirect(const SignedOut(), '/'), '/sign-in');
      expect(authRedirect(const SignedOut(), '/splash'), '/sign-in');
      expect(authRedirect(const SignedOut(), '/sign-in'), isNull);
      expect(authRedirect(Harness.signedIn, '/sign-in'), '/');
      expect(authRedirect(Harness.signedIn, '/splash'), '/');
      expect(authRedirect(Harness.signedIn, '/'), isNull);
    });
  });

  group('nothing before login', () {
    testWidgets('no repository is built while signed out or unknown', (
      tester,
    ) async {
      h = Harness(initialState: const AuthUnknown());
      await h.pumpApp(tester);
      h.auth.emit(const SignedOut());
      await h.settle(tester);
      await h.share(tester, 'https://example.com/a');

      expect(h.factoryCalls, isEmpty);

      h.auth.emit(Harness.signedIn);
      await h.settle(tester);

      expect(h.factoryCalls, ['test-uid']);
    });

    testWidgets('a new account gets its own repository', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);
      h.auth.emit(const SignedOut());
      await h.settle(tester);
      h.auth.emit(const SignedIn(AuthUser(uid: 'second')));
      await h.settle(tester);

      expect(h.factoryCalls, ['test-uid', 'second']);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });
  });

  group('share', () {
    testWidgets('while signed out it is queued, bannered, then flushed once '
        'after sign-in; another account\'s entry is left alone', (
      tester,
    ) async {
      h = Harness();
      await h.queue.enqueue(
        PendingShare(
          url: 'https://example.com/theirs',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'someone-else',
        ),
      );
      await h.pumpApp(tester);

      await h.share(tester, 'https://example.com/mine');

      expect(find.byType(SignInScreen), findsOneWidget);
      expect(find.text(_banner), findsOneWidget);
      expect(h.store.snapshot, isEmpty);
      expect(
        h.queue.entries.map((e) => e.url),
        contains('https://example.com/mine'),
      );

      await tester.tap(find.text('Continue with Google'));
      await h.settle(tester);

      expect(h.store.snapshot.map((b) => b.url), ['https://example.com/mine']);
      expect(h.repo.upserts, 1);
      expect(h.queue.entries.single.uid, 'someone-else');
      expect(find.text('Saved 1 shared link'), findsOneWidget);
      expect(find.text(_banner), findsNothing);

      // Resuming does not save it again.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);
      expect(h.repo.upserts, 1);
    });

    testWidgets('cold-start share before auth resolves is flushed after '
        'sign-in', (tester) async {
      h = Harness(
        initialState: const AuthUnknown(),
        initialShare: 'https://example.com/cold',
      );
      await h.pumpApp(tester);

      expect(h.queue.entries.single.url, 'https://example.com/cold');

      h.auth.emit(Harness.signedIn);
      await h.settle(tester);

      expect(h.store.snapshot.single.url, 'https://example.com/cold');
      expect(h.queue.entries, isEmpty);
      expect(h.repo.upserts, 1);
    });

    testWidgets('initial share while signed in is saved', (tester) async {
      h = Harness(
        initialState: Harness.signedIn,
        initialShare: 'https://example.com/initial',
      );
      await h.pumpApp(tester);

      expect(h.store.snapshot.single.url, 'https://example.com/initial');
      expect(h.store.snapshot.single.savedFrom, SavedFrom.share);
    });

    testWidgets('while signed in it is saved with a confirmation', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      await h.share(tester, 'https://example.com/a');

      expect(h.store.snapshot.single.url, 'https://example.com/a');
      expect(h.store.snapshot.single.savedFrom, SavedFrom.share);
      expect(find.text('Saved to Bookmarks'), findsOneWidget);
      expect(h.queue.entries, isEmpty);
    });

    testWidgets('an invalid share shows an error', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      await h.share(tester, 'just some text');

      expect(find.text("That doesn't look like a web link"), findsOneWidget);
      expect(h.store.snapshot, isEmpty);
      expect(h.queue.entries, isEmpty);
    });

    testWidgets('an invalid share while signed out shows an error and no '
        'banner', (tester) async {
      h = Harness();
      await h.pumpApp(tester);

      await h.share(tester, 'mailto:a@b.c');

      expect(find.text("That doesn't look like a web link"), findsOneWidget);
      expect(find.text(_banner), findsNothing);
      expect(h.queue.entries, isEmpty);
    });

    testWidgets('the same link shared twice within the window is saved once', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      h.intake.controller
        ..add('https://example.com/a')
        ..add('https://example.com/a');
      await h.settle(tester);

      expect(h.repo.upserts, 1);
    });

    testWidgets('resume drains the native inbox and reports the count', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);
      h.queue.nativeInbox = [
        PendingShare(
          url: 'https://example.com/from-extension',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'test-uid',
        ),
      ];
      final drainsBefore = h.queue.drainCalls;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);

      expect(h.queue.drainCalls, drainsBefore + 1);
      expect(h.store.snapshot.single.url, 'https://example.com/from-extension');
      expect(find.text('Saved 1 shared link'), findsOneWidget);
    });
  });

  group('signed-in scope', () {
    testWidgets('the Add sheet saves through the session repository', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      await tester.tap(find.text('Add'));
      await h.settle(tester);
      await tester.enterText(find.byType(TextField), 'https://example.com/add');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await h.settle(tester);

      expect(h.store.snapshot.single.url, 'https://example.com/add');
      expect(h.store.snapshot.single.savedFrom, SavedFrom.add);
      expect(h.factoryCalls, ['test-uid']);
    });

    testWidgets('sign-out with unsynced saves asks first; cancel keeps the '
        'session', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      h.store.waitForPendingWritesFailure = const Offline();
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);

      expect(find.text('Unsynced links'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await h.settle(tester);

      expect(h.auth.signOutCalls, 0);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });

    testWidgets('sign-out with unsynced saves can be forced', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      h.store.waitForPendingWritesFailure = const Offline();
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out anyway'));
      await h.settle(tester);

      expect(h.auth.signOutCalls, 1);
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('sign-out with nothing pending needs no confirmation', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);

      expect(find.text('Unsynced links'), findsNothing);
      expect(h.auth.signOutCalls, 1);
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('fetchMetadata off (web) leaves saves pending and fetches '
        'nothing', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      h.fetcher.script(
        'https://example.com/web',
        const Ok(Metadata(title: 'Rich', imageUrl: 'https://i/x.jpg')),
      );
      await h.pumpApp(tester, fetchMetadata: false);

      await h.share(tester, 'https://example.com/web');

      final saved = h.store.snapshot.single;
      expect(saved.metadataStatus, MetadataStatus.pending);
      expect(saved.title, isNull);
      expect(h.fetcher.calls, isEmpty);
    });

    testWidgets('fetchMetadata on enriches the same save', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      h.fetcher.script(
        'https://example.com/web',
        const Ok(Metadata(title: 'Rich', imageUrl: 'https://i/x.jpg')),
      );
      await h.pumpApp(tester);

      await h.share(tester, 'https://example.com/web');

      expect(h.store.snapshot.single.metadataStatus, MetadataStatus.complete);
      expect(h.fetcher.calls, hasLength(1));
    });

    testWidgets('a rebuild with the same uid keeps the session', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await h.settle(tester);

      expect(tester.takeException(), isNull);
      expect(h.factoryCalls, ['test-uid']);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });

    testWidgets('enrichment follows the dependency flag', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);
      expect(
        tester.widget<EnrichmentRunner>(find.byType(EnrichmentRunner)).enabled,
        isFalse,
      );

      await tester.pumpWidget(const SizedBox());
      await h.pumpApp(tester, enrichmentEnabled: true);
      expect(
        tester.widget<EnrichmentRunner>(find.byType(EnrichmentRunner)).enabled,
        isTrue,
      );
    });
  });

  group('sign-out cache clearing', () {
    testWidgets('clears the local cache once, after sign-out', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);
      expect(h.clearCacheCalls, 0);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);

      expect(h.auth.signOutCalls, 1);
      expect(h.clearCacheCalls, 1);
      expect(find.byType(SignInScreen), findsOneWidget);
    });

    testWidgets('does not clear on sign-in or while restoring the session', (
      tester,
    ) async {
      h = Harness(initialState: const AuthUnknown());
      await h.pumpApp(tester);
      h.auth.emit(const SignedOut());
      await h.settle(tester);
      h.auth.emit(Harness.signedIn);
      await h.settle(tester);

      expect(h.clearCacheCalls, 0);
    });

    testWidgets('a failing clear does not break signing in again', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      h.clearCacheFails = true;
      await h.pumpApp(tester);

      h.auth.emit(const SignedOut());
      await h.settle(tester);
      h.auth.emit(Harness.signedIn);
      await h.settle(tester);

      expect(tester.takeException(), isNull);
      expect(h.clearCacheCalls, 1);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });
  });

  testWidgets('theme: Material 3, light and dark, follows the system', (
    tester,
  ) async {
    h = Harness();
    await h.pumpApp(tester);

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'Bookmarks');
    expect(app.themeMode, ThemeMode.system);
    expect(app.theme!.useMaterial3, isTrue);
    expect(app.theme!.colorScheme.brightness, Brightness.light);
    expect(app.darkTheme!.colorScheme.brightness, Brightness.dark);
    expect(app.debugShowCheckedModeBanner, isFalse);
  });
}
