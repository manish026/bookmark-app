import 'dart:async';

import 'package:bookmark_app/di/session_host.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_auth/features_auth.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const _emptyTitle = 'Save links from anywhere';
const _promptTitle = 'Keep your links safe and on all your devices';

Bookmark _bookmark(String url, DateTime createdAt, {String? title}) => Bookmark(
  id: bookmarkIdFor(url),
  url: url,
  normalizedUrl: url,
  source: BookmarkSource.web,
  metadataStatus: title == null
      ? MetadataStatus.pending
      : MetadataStatus.complete,
  status: BookmarkStatus.unread,
  createdAt: createdAt,
  updatedAt: createdAt,
  savedFrom: SavedFrom.add,
  title: title,
);

void main() {
  late Harness h;

  tearDown(() => h.dispose());

  group('launch', () {
    testWidgets('unknown shows only the splash, then the guest list; no '
        'sign-in screen anywhere', (tester) async {
      h = Harness(initialState: const AuthUnknown());
      await h.pumpApp(tester);

      expect(find.byKey(const ValueKey('splash')), findsOneWidget);
      expect(find.byType(BookmarkListScreen), findsNothing);

      await h.signOut(tester);

      expect(find.byKey(const ValueKey('splash')), findsNothing);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(find.text(_emptyTitle), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      expect(h.factoryCalls, isEmpty);
    });

    testWidgets('signed out at launch opens the guest list directly', (
      tester,
    ) async {
      h = Harness();
      await h.pumpApp(tester);

      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(find.text('Paste a link'), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
      expect(h.factoryCalls, isEmpty);
    });

    testWidgets('signed in at launch goes straight to the list', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(h.factoryCalls, ['test-uid']);
    });

    testWidgets('unknown then signed in builds the account scope only', (
      tester,
    ) async {
      h = Harness(initialState: const AuthUnknown());
      await h.pumpApp(tester);

      await h.signIn(tester);

      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(h.factoryCalls, ['test-uid']);
    });
  });

  group('guest mode', () {
    testWidgets('the guest avatar opens the sign-in sheet', (tester) async {
      h = Harness();
      await h.pumpApp(tester);

      expect(find.byTooltip('Account'), findsNothing);
      await tester.tap(find.byTooltip('Sign in'));
      await h.settle(tester);
      expect(find.byType(SignInSheet), findsOneWidget);
    });

    testWidgets('Add saves into the guest store at once, without a banner', (
      tester,
    ) async {
      h = Harness();
      await h.pumpApp(tester);

      await h.add(tester, 'https://example.com/add');

      expect(h.localStore.snapshot.single.url, 'https://example.com/add');
      expect(h.localStore.snapshot.single.savedFrom, SavedFrom.add);
      expect(find.text('example.com'), findsOneWidget);
      expect(find.text('Sign in to save your link'), findsNothing);
      expect(h.store.snapshot, isEmpty);
    });

    testWidgets('never builds the Firestore repository: add, share, delete, '
        'undo and resume', (tester) async {
      h = Harness();
      await h.pumpApp(tester);

      await h.add(tester, 'https://example.com/a');
      await h.share(tester, 'https://example.com/b');
      await tester.drag(find.byType(Dismissible).first, const Offset(-600, 0));
      await h.settle(tester);
      await tester.tap(find.text('Undo'));
      await h.settle(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);

      expect(h.factoryCalls, isEmpty);
      expect(h.localStore.snapshot, hasLength(2));
    });

    testWidgets('a share is saved locally with a confirmation, no queue', (
      tester,
    ) async {
      h = Harness();
      await h.pumpApp(tester);

      await h.share(tester, 'https://example.com/shared');

      expect(h.localStore.snapshot.single.url, 'https://example.com/shared');
      expect(h.localStore.snapshot.single.savedFrom, SavedFrom.share);
      expect(find.text('Saved to Bookmarks'), findsOneWidget);
      expect(h.queue.entries, isEmpty);
    });

    testWidgets('an invalid share shows an error and saves nothing', (
      tester,
    ) async {
      h = Harness();
      await h.pumpApp(tester);

      await h.share(tester, 'mailto:a@b.c');

      expect(find.text("That doesn't look like a web link"), findsOneWidget);
      expect(h.localStore.snapshot, isEmpty);
      expect(h.queue.entries, isEmpty);
    });

    testWidgets('a cold-start share while auth is unknown is queued, then '
        'saved once into the guest store', (tester) async {
      h = Harness(
        initialState: const AuthUnknown(),
        initialShare: 'https://example.com/cold',
      );
      await h.pumpApp(tester);

      expect(h.queue.entries.single.url, 'https://example.com/cold');
      expect(h.queue.entries.single.uid, isNull);

      await h.signOut(tester);

      expect(h.localStore.snapshot.single.url, 'https://example.com/cold');
      expect(h.queue.entries, isEmpty);
      expect(h.local.upserts, 1);
      expect(find.text('Saved 1 shared link'), findsOneWidget);
    });

    testWidgets('resume drains the native inbox into the guest store, but '
        "never another account's entries", (tester) async {
      h = Harness();
      await h.pumpApp(tester);
      h.queue.nativeInbox = [
        PendingShare(
          url: 'https://example.com/from-extension',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
        ),
        PendingShare(
          url: 'https://example.com/theirs',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'someone-else',
        ),
      ];
      final drainsBefore = h.queue.drainCalls;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);

      expect(h.queue.drainCalls, drainsBefore + 1);
      expect(
        h.localStore.snapshot.single.url,
        'https://example.com/from-extension',
      );
      expect(h.queue.entries.single.uid, 'someone-else');
      expect(find.text('Saved 1 shared link'), findsOneWidget);
    });

    testWidgets('"Sync across devices" opens the sign-in sheet, which signs '
        'in and lands on the account list', (tester) async {
      h = Harness();
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sync across devices'));
      await h.settle(tester);
      expect(find.byType(SignInSheet), findsOneWidget);

      await tester.tap(find.text('Continue with Google'));
      await h.settle(tester);

      expect(h.auth.signInCalls, 1);
      expect(find.byType(SignInSheet), findsNothing);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(h.factoryCalls, ['test-uid']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('web flags: guest saves stay pending and fetch nothing', (
      tester,
    ) async {
      h = Harness();
      h.fetcher.script(
        'https://example.com/web',
        const Ok(Metadata(title: 'Rich')),
      );
      await h.pumpApp(tester, fetchMetadata: false);

      await h.add(tester, 'https://example.com/web');

      expect(
        h.localStore.snapshot.single.metadataStatus,
        MetadataStatus.pending,
      );
      expect(h.fetcher.calls, isEmpty);
      expect(
        tester.widget<EnrichmentRunner>(find.byType(EnrichmentRunner)).enabled,
        isFalse,
      );
    });

    testWidgets('guest saves fetch metadata on native', (tester) async {
      h = Harness();
      h.fetcher.script(
        'https://example.com/rich',
        const Ok(Metadata(title: 'Rich Title')),
      );
      await h.pumpApp(tester);

      await h.add(tester, 'https://example.com/rich');

      expect(h.localStore.snapshot.single.title, 'Rich Title');
      expect(find.text('Rich Title'), findsOneWidget);
    });
  });

  group('soft sign-in prompt', () {
    testWidgets('appears once after the first card has its details; "Not '
        'now" is persisted and it does not come back this session', (
      tester,
    ) async {
      h = Harness(prompt: true);
      h.fetcher.script(
        'https://example.com/first',
        const Ok(Metadata(title: 'First Card')),
      );
      h.gatedFetcher.gate = Completer<void>();
      await h.pumpApp(tester, enrichmentEnabled: true);

      await h.add(tester, 'https://example.com/first');
      expect(find.text('example.com'), findsOneWidget);
      expect(find.text(_promptTitle), findsNothing);

      h.gatedFetcher.gate!.complete();
      await h.settle(tester);
      expect(find.text('First Card'), findsOneWidget);
      expect(find.text(_promptTitle), findsOneWidget);
      expect(h.promptStore.state.promptsShown, 1);

      await tester.tap(find.text('Not now'));
      await h.settle(tester);
      expect(find.text(_promptTitle), findsNothing);
      expect(h.auth.signInCalls, 0);

      h.fetcher.script(
        'https://example.com/second',
        const Ok(Metadata(title: 'Second Card')),
      );
      await h.add(tester, 'https://example.com/second');
      await h.add(tester, 'https://example.com/third');
      expect(find.text(_promptTitle), findsNothing);
      expect(h.promptStore.state.promptsShown, 1);
      expect(h.promptStore.state.saveCount, 3);
    });

    testWidgets('"Continue with Google" in the prompt opens the sign-in '
        'sheet', (tester) async {
      h = Harness(prompt: true);
      await h.pumpApp(tester);

      await h.add(tester, 'https://example.com/first');
      expect(find.text(_promptTitle), findsOneWidget);
      await tester.tap(find.text('Continue with Google'));
      await h.settle(tester);

      expect(find.byType(SignInSheet), findsOneWidget);
    });

    testWidgets('after signing out, the first guest save offers it again '
        '(every session starts fresh)', (tester) async {
      h = Harness(initialState: Harness.signedIn, prompt: true);
      await h.pumpApp(tester);
      await h.add(tester, 'https://example.com/account');

      await h.signOut(tester);
      await h.add(tester, 'https://example.com/guest');

      expect(h.localStore.snapshot.single.url, 'https://example.com/guest');
      expect(find.text(_promptTitle), findsOneWidget);
    });

    testWidgets('a signed-in user never sees it', (tester) async {
      h = Harness(initialState: Harness.signedIn, prompt: true);
      await h.pumpApp(tester);

      await h.add(tester, 'https://example.com/first');

      expect(h.store.snapshot, hasLength(1));
      expect(find.text(_promptTitle), findsNothing);
      expect(h.promptStore.state.promptsShown, 0);
    });
  });

  group('guest to account', () {
    testWidgets('guest links upload once on sign-in, keep createdAt, the '
        'guest store empties and the merged list shows', (tester) async {
      // Tall enough for all three (taller) cards to be built.
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      h = Harness();
      await h.localStore.upsert(
        _bookmark('https://example.com/g1', DateTime.utc(2026, 1, 1)),
      );
      await h.localStore.upsert(
        _bookmark('https://example.com/g2', DateTime.utc(2026, 1, 2)),
      );
      await h.store.upsert(
        _bookmark(
          'https://example.com/acct',
          DateTime.utc(2025, 6, 1),
          title: 'From Another Device',
        ),
      );
      await h.pumpApp(tester);

      await h.signIn(tester);

      expect(h.localStore.snapshot, isEmpty);
      final byUrl = {for (final b in h.store.snapshot) b.url: b};
      expect(byUrl.keys, hasLength(3));
      expect(
        byUrl['https://example.com/g1']!.createdAt,
        DateTime.utc(2026, 1, 1),
      );
      expect(find.text('Added 2 saved links to your account'), findsOneWidget);
      expect(find.text('From Another Device'), findsOneWidget);
      // The two untitled guest links (still fetching, host in the meta
      // line) plus the account link's site line.
      expect(find.text('Fetching article…'), findsNWidgets(2));
      expect(find.text('example.com'), findsNWidgets(3));
      final uploads = h.repo.upserts;
      expect(uploads, 2);

      await h.signOut(tester);
      await h.signIn(tester);

      expect(h.repo.upserts, uploads, reason: 'migrated exactly once');
    });

    testWidgets('one link uses the singular message', (tester) async {
      h = Harness();
      await h.localStore.upsert(
        _bookmark('https://example.com/g1', DateTime.utc(2026)),
      );
      await h.pumpApp(tester);

      await h.signIn(tester);

      expect(find.text('Added 1 saved link to your account'), findsOneWidget);
    });

    testWidgets('an empty guest store migrates nothing and says nothing', (
      tester,
    ) async {
      h = Harness();
      await h.pumpApp(tester);

      await h.signIn(tester);

      expect(h.repo.upserts, 0);
      expect(find.textContaining('to your account'), findsNothing);
    });

    testWidgets('a failed upload keeps the guest data quietly and retries at '
        'the next session start', (tester) async {
      h = Harness();
      await h.localStore.upsert(
        _bookmark('https://example.com/g1', DateTime.utc(2026)),
      );
      h.store.upsertFailure = const Offline();
      await h.pumpApp(tester);

      await h.signIn(tester);

      expect(h.localStore.snapshot, hasLength(1));
      expect(find.textContaining('to your account'), findsNothing);
      expect(find.byType(SnackBar), findsNothing);

      h.store.upsertFailure = null;
      await h.signOut(tester);
      expect(find.text('example.com'), findsOneWidget, reason: 'still local');
      await h.signIn(tester);

      expect(h.localStore.snapshot, isEmpty);
      expect(h.store.snapshot.single.url, 'https://example.com/g1');
      expect(find.text('Added 1 saved link to your account'), findsOneWidget);
    });

    testWidgets('a failed upload retries when the app resumes', (tester) async {
      h = Harness();
      await h.localStore.upsert(
        _bookmark('https://example.com/g1', DateTime.utc(2026)),
      );
      h.store.upsertFailure = const Offline();
      await h.pumpApp(tester);
      await h.signIn(tester);
      expect(h.localStore.snapshot, hasLength(1));

      h.store.upsertFailure = null;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await h.settle(tester);
      expect(h.localStore.snapshot, hasLength(1), reason: 'not while paused');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);

      expect(h.localStore.snapshot, isEmpty);
      expect(h.store.snapshot.single.url, 'https://example.com/g1');
      expect(find.text('Added 1 saved link to your account'), findsOneWidget);
    });

    testWidgets('a failed upload retries every 60 seconds while signed in, '
        'and stops once the guest store is empty', (tester) async {
      h = Harness();
      await h.localStore.upsert(
        _bookmark('https://example.com/g1', DateTime.utc(2026)),
      );
      h.store.upsertFailure = const Offline();
      await h.pumpApp(tester);
      await h.signIn(tester);
      final afterFirst = h.repo.upserts;

      await tester.pump(const Duration(seconds: 30));
      await h.settle(tester);
      expect(h.repo.upserts, afterFirst, reason: 'not before 60 seconds');

      await tester.pump(const Duration(seconds: 30));
      await h.settle(tester);
      expect(h.repo.upserts, afterFirst + 1, reason: 'one retry at 60s');

      h.store.upsertFailure = null;
      await tester.pump(const Duration(seconds: 60));
      await h.settle(tester);
      expect(h.localStore.snapshot, isEmpty);
      final done = h.repo.upserts;

      await tester.pump(const Duration(seconds: 120));
      await h.settle(tester);
      expect(h.repo.upserts, done, reason: 'nothing left to retry');
    });

    testWidgets('a refused guest link is not sent again: no 60-second '
        'retry, no retry on resume or at the next session start', (
      tester,
    ) async {
      h = Harness();
      final bad = _bookmark('https://example.com/refused', DateTime.utc(2026));
      await h.localStore.upsert(bad);
      h.store.rejectLater[bad.id] = const PermissionDenied('rules');
      await h.pumpApp(tester);
      await h.signIn(tester);
      final afterFirst = h.repo.upserts;
      expect(h.skippedGuestLinks.ids, {bad.id});

      await tester.pump(const Duration(seconds: 61));
      await h.settle(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);
      await h.signOut(tester);
      await h.signIn(tester);

      expect(h.repo.upserts, afterFirst);
      expect(h.localStore.snapshot.single.id, bad.id);
    });

    testWidgets('after signing out, a refused guest link is explained as '
        'staying on this device', (tester) async {
      h = Harness();
      final bad = _bookmark('https://example.com/refused', DateTime.utc(2026));
      await h.localStore.upsert(bad);
      h.store.rejectLater[bad.id] = const PermissionDenied('rules');
      await h.pumpApp(tester);
      await h.signIn(tester);

      await h.signOut(tester);

      expect(
        find.text(
          "1 link on this device couldn't be added to an account. It stays "
          'on this device.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('after signing out, guest links that never reached an '
        'account stay on the device and the user is told where they go', (
      tester,
    ) async {
      h = Harness();
      await h.localStore.upsert(
        _bookmark('https://example.com/g1', DateTime.utc(2026)),
      );
      h.store.upsertFailure = const Offline();
      await h.pumpApp(tester);
      await h.signIn(tester);

      await h.signOut(tester);

      expect(find.text('example.com'), findsOneWidget);
      expect(
        find.text(
          "1 link on this device isn't in your account yet. It will be "
          'added to the next account you sign in with.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('signing out while the upload is unconfirmed keeps the guest '
        'data', (tester) async {
      h = Harness();
      await h.localStore.upsert(
        _bookmark('https://example.com/g1', DateTime.utc(2026)),
      );
      h.repo.gate = Completer<void>();
      await h.pumpApp(tester);

      await h.signIn(tester);
      await h.signOut(tester);
      h.repo.gate!.complete();
      await h.settle(tester);

      expect(h.localStore.snapshot, hasLength(1));
      expect(find.textContaining('to your account'), findsNothing);
      expect(find.text('example.com'), findsOneWidget);
    });

    testWidgets('guest-tagged queue leftovers move into the new account; '
        "another account's entry stays", (tester) async {
      h = Harness();
      await h.queue.enqueue(
        PendingShare(
          url: 'https://example.com/leftover',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: guestUid,
        ),
      );
      await h.queue.enqueue(
        PendingShare(
          url: 'https://example.com/theirs',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'someone-else',
        ),
      );
      h.localStore.upsertFailure = const Unknown('disk full');
      await h.pumpApp(tester);
      expect(h.queue.entries, hasLength(2), reason: 'guest save failed');

      await h.signIn(tester);

      expect(h.store.snapshot.single.url, 'https://example.com/leftover');
      expect(h.queue.entries.single.uid, 'someone-else');
    });
  });

  group('account to guest', () {
    testWidgets('sign-out returns to the empty guest list, not the account '
        'data, and clears the cache once', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      await h.store.upsert(
        _bookmark(
          'https://example.com/acct',
          DateTime.utc(2026),
          title: 'Account Only',
        ),
      );
      await h.pumpApp(tester);
      expect(find.text('Account Only'), findsOneWidget);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);

      expect(h.auth.signOutCalls, 1);
      expect(h.clearCacheCalls, 1);
      expect(find.text('Account Only'), findsNothing);
      expect(find.text(_emptyTitle), findsOneWidget);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('a new account gets its own repository', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      await h.signOut(tester);
      await h.signIn(tester, const AuthUser(uid: 'second'));

      expect(h.factoryCalls, ['test-uid', 'second']);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });

    testWidgets('signing out and back in again shows a working list', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      for (var i = 0; i < 2; i++) {
        await h.signOut(tester);
        expect(find.text(_emptyTitle), findsOneWidget);
        await h.signIn(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(BookmarkListScreen), findsOneWidget);
      }
      expect(h.factoryCalls, ['test-uid', 'test-uid', 'test-uid']);

      await h.add(tester, 'https://example.com/after');
      expect(h.store.snapshot.single.url, 'https://example.com/after');
    });

    testWidgets('signing back in a frame after signing out never duplicates '
        'a key or reuses the old scope', (tester) async {
      // Regression: a fast sign-in right after sign-out used to rebuild the
      // previous session's page as well, mounting a navigator GlobalKey
      // twice. Each scope must serve exactly one session.
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      h.auth.emit(const SignedOut());
      await tester.pump(const Duration(milliseconds: 16));
      h.auth.emit(Harness.signedIn);
      await h.settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(h.factoryCalls, ['test-uid', 'test-uid']);
      // Not a sign-out the user confirmed (design 6.3): the cache stays.
      expect(h.clearCacheCalls, 0);
    });

    testWidgets('sign-out and sign-in in the same frame still starts a fresh '
        'session', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      h.auth
        ..emit(const SignedOut())
        ..emit(Harness.signedIn);
      await h.settle(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(find.byType(SessionHost), findsOneWidget);
      expect(h.factoryCalls, ['test-uid', 'test-uid']);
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
  });

  group('signed-in shares', () {
    testWidgets('initial share while signed in is saved', (tester) async {
      h = Harness(
        initialState: Harness.signedIn,
        initialShare: 'https://example.com/initial',
      );
      await h.pumpApp(tester);

      expect(h.store.snapshot.single.url, 'https://example.com/initial');
      expect(h.store.snapshot.single.savedFrom, SavedFrom.share);
    });

    testWidgets('a cold-start share before auth resolves goes to the account '
        'that signs in', (tester) async {
      h = Harness(
        initialState: const AuthUnknown(),
        initialShare: 'https://example.com/cold',
      );
      await h.pumpApp(tester);

      await h.signIn(tester);

      expect(h.store.snapshot.single.url, 'https://example.com/cold');
      expect(h.localStore.snapshot, isEmpty);
      expect(h.queue.entries, isEmpty);
      expect(h.repo.upserts, 1);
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

    testWidgets('resume drains the native inbox and reports the count; '
        "another account's entry is left alone", (tester) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);
      h.queue.nativeInbox = [
        PendingShare(
          url: 'https://example.com/from-extension',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'test-uid',
        ),
        PendingShare(
          url: 'https://example.com/theirs',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: 'someone-else',
        ),
      ];
      final drainsBefore = h.queue.drainCalls;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);

      expect(h.queue.drainCalls, drainsBefore + 1);
      expect(h.store.snapshot.single.url, 'https://example.com/from-extension');
      expect(h.queue.entries.single.uid, 'someone-else');
      expect(find.text('Saved 1 shared link'), findsOneWidget);

      // Resuming again does not save it twice.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await h.settle(tester);
      expect(h.repo.upserts, 1);
    });
  });

  group('signed-in scope', () {
    testWidgets('the avatar menu shows the account email and signs out', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      expect(find.byTooltip('Sign in'), findsNothing);
      await tester.tap(find.byTooltip('Account'));
      await h.settle(tester);
      expect(find.text('test@example.com'), findsOneWidget);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);

      expect(h.auth.signOutCalls, 1);
      expect(find.byTooltip('Sign in'), findsOneWidget);
    });

    testWidgets('a user without email is labelled by display name', (
      tester,
    ) async {
      h = Harness(
        initialState: const SignedIn(
          AuthUser(uid: 'test-uid', displayName: 'Only Name'),
        ),
      );
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('Account'));
      await h.settle(tester);
      expect(find.text('Only Name'), findsOneWidget);
    });

    testWidgets('the Add sheet saves through the session repository', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);

      await h.add(tester, 'https://example.com/add');

      expect(h.store.snapshot.single.url, 'https://example.com/add');
      expect(h.store.snapshot.single.savedFrom, SavedFrom.add);
      expect(h.localStore.snapshot, isEmpty);
      expect(h.factoryCalls, ['test-uid']);
    });

    testWidgets('sign-out with unsynced saves asks first; cancel keeps the '
        'session', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      // A save the server never received (offline).
      h.store.offline = true;
      await h.store.upsert(
        _bookmark('https://example.com/unsent', DateTime.utc(2026)),
      );
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);

      expect(find.text('Unsynced links'), findsOneWidget);
      expect(
        find.textContaining('Your synced links stay in your account'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await h.settle(tester);

      expect(h.auth.signOutCalls, 0);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });

    testWidgets('sign-out with unsynced saves can be forced and lands on the '
        'guest list', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      // A save the server never received (offline).
      h.store.offline = true;
      await h.store.upsert(
        _bookmark('https://example.com/unsent', DateTime.utc(2026)),
      );
      await h.pumpApp(tester);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out anyway'));
      await h.settle(tester);

      expect(h.auth.signOutCalls, 1);
      expect(find.text(_emptyTitle), findsOneWidget);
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
      expect(find.text(_emptyTitle), findsOneWidget);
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
    testWidgets('does not clear on sign-in or while restoring the session', (
      tester,
    ) async {
      h = Harness(initialState: const AuthUnknown());
      await h.pumpApp(tester);
      await h.signOut(tester);
      await h.signIn(tester);

      expect(h.clearCacheCalls, 0);
    });

    testWidgets('a failing clear does not break signing in again', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      h.clearCacheFails = true;
      await h.pumpApp(tester);

      await _tapSignOut(h, tester);
      await h.signIn(tester);

      expect(tester.takeException(), isNull);
      expect(h.clearCacheCalls, 1);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });

    testWidgets('a sign-out the user did not confirm (revoked token, auth '
        'error) keeps the cache and its unsent saves', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      h.store.offline = true;
      await h.pumpApp(tester);
      await h.add(tester, 'https://example.com/unsent');
      expect(h.store.pendingIds, hasLength(1));

      await h.signOut(tester);

      expect(h.clearCacheCalls, 0);
      expect(h.store.snapshot.single.url, 'https://example.com/unsent');
      expect(find.text(_emptyTitle), findsOneWidget);
    });

    testWidgets('a confirmed sign-out warns with the real unsynced count, '
        'moves unsent saves into the queue before clearing, and they upload '
        'at the next sign-in', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      h.store.offline = true;
      await h.pumpApp(tester);
      await h.add(tester, 'https://example.com/one');
      await h.add(tester, 'https://example.com/two');
      await h.queue.enqueue(
        PendingShare(
          url: 'https://example.com/queued',
          savedFrom: SavedFrom.share,
          queuedAt: DateTime.utc(2026),
          uid: Harness.user.uid,
        ),
      );

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);
      expect(
        find.textContaining("3 changes haven't synced yet"),
        findsOneWidget,
      );
      expect(h.auth.signOutCalls, 0);

      await tester.tap(find.text('Sign out anyway'));
      await h.settle(tester);

      expect(h.auth.signOutCalls, 1);
      expect(h.clearCacheCalls, 1);
      // The clear destroyed the unsent writes; the queue still has them.
      expect(h.store.snapshot, isEmpty);
      expect(h.queue.entries.map((e) => (e.url, e.uid)).toSet(), {
        ('https://example.com/one', Harness.user.uid),
        ('https://example.com/two', Harness.user.uid),
        ('https://example.com/queued', Harness.user.uid),
      });

      h.store.offline = false;
      await h.signIn(tester);

      expect(h.store.snapshot.map((b) => b.url).toSet(), {
        'https://example.com/one',
        'https://example.com/two',
        'https://example.com/queued',
      });
      expect(h.queue.entries, isEmpty);
    });

    testWidgets('the account scope is torn down before the cache clear '
        'starts, so nothing in it can restart Firestore meanwhile', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      bool? listShownAtClear;
      bool? enrichmentAtClear;
      h.onClearStart = () {
        listShownAtClear = find
            .byType(BookmarkListScreen)
            .evaluate()
            .isNotEmpty;
        enrichmentAtClear = find.byType(EnrichmentRunner).evaluate().isNotEmpty;
      };
      await h.pumpApp(tester);

      await _tapSignOut(h, tester);

      expect(h.clearCacheCalls, 1);
      expect(listShownAtClear, isFalse);
      expect(enrichmentAtClear, isFalse);
      expect(find.byType(BookmarkListScreen), findsOneWidget);
    });

    testWidgets('while the cache is cleared even the guest scope waits (the '
        'splash shows)', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      h.clearGate = Completer<void>();
      await h.pumpApp(tester);

      await _tapSignOut(h, tester);

      expect(h.auth.currentState, isA<SignedOut>());
      expect(find.byKey(const ValueKey('splash')), findsOneWidget);
      expect(find.byType(BookmarkListScreen), findsNothing);

      h.clearGate!.complete();
      await h.settle(tester);
      expect(find.text(_emptyTitle), findsOneWidget);
    });

    group("another account's unsent writes (finding 1)", () {
      testWidgets('a sign-out the user did not confirm marks the account; '
          'its next sign-in unmarks it once its writes reached the server', (
        tester,
      ) async {
        h = Harness(initialState: Harness.signedIn);
        h.store.offline = true;
        await h.pumpApp(tester);
        await h.add(tester, 'https://example.com/unsent');

        await h.signOut(tester);
        expect(h.unsyncedAccounts.uids, {Harness.user.uid});

        // Back while still offline: the writes cannot be confirmed yet.
        await h.signIn(tester);
        expect(h.unsyncedAccounts.uids, {Harness.user.uid});

        // Online again: the retry confirms them and unmarks the account.
        h.store.offline = false;
        await tester.pump(const Duration(seconds: 60));
        await h.settle(tester);
        expect(h.unsyncedAccounts.uids, isEmpty);
      });

      testWidgets('a confirmed sign-out marks nothing', (tester) async {
        h = Harness(initialState: Harness.signedIn);
        await h.pumpApp(tester);

        await _tapSignOut(h, tester);

        expect(h.auth.signOutCalls, 1);
        expect(h.unsyncedAccounts.uids, isEmpty);
        expect(h.clearCacheCalls, 1);
      });

      testWidgets('a failed confirmed sign-out followed by an auth error still '
          'marks the account', (tester) async {
        h = Harness(initialState: Harness.signedIn);
        h.auth.signOutResult = const Err(Unknown('boom'));
        await h.pumpApp(tester);
        await _tapSignOut(h, tester);
        expect(h.unsyncedAccounts.uids, isEmpty);

        await h.signOut(tester);

        expect(h.unsyncedAccounts.uids, {Harness.user.uid});
      });

      testWidgets('while another account is marked, a confirmed sign-out '
          'signs out but keeps the cache', (tester) async {
        h = Harness(initialState: Harness.signedIn);
        h.unsyncedAccounts.uids.add('account-a');
        await h.pumpApp(tester);

        await _tapSignOut(h, tester);

        expect(h.auth.signOutCalls, 1);
        expect(h.clearCacheCalls, 0);
        expect(find.text(_emptyTitle), findsOneWidget);
        expect(h.unsyncedAccounts.uids, {'account-a'});
      });
    });

    testWidgets('an offline delete is counted, survives the cache clear, and '
        'is replayed at the next sign-in so the link does not come back', (
      tester,
    ) async {
      h = Harness(initialState: Harness.signedIn);
      await h.pumpApp(tester);
      await h.add(tester, 'https://example.com/gone');
      h.store.offline = true;
      await tester.drag(find.byType(Dismissible).first, const Offset(-600, 0));
      await h.settle(tester);
      // Let the undo snackbar go.
      await tester.pump(const Duration(seconds: 10));
      await h.settle(tester);
      expect(h.store.snapshot, isEmpty);

      await tester.tap(find.byTooltip('More options'));
      await h.settle(tester);
      await tester.tap(find.text('Sign out'));
      await h.settle(tester);
      expect(find.textContaining("1 change hasn't synced yet"), findsOneWidget);
      await tester.tap(find.text('Sign out anyway'));
      await h.settle(tester);
      expect(h.clearCacheCalls, 1);
      // The clear dropped the delete: the server still has the link.
      expect(h.store.snapshot.single.url, 'https://example.com/gone');

      h.store.offline = false;
      await h.signIn(tester);

      expect(h.store.snapshot, isEmpty);
      expect(await h.store.deletes.idsFor(Harness.user.uid), isEmpty);
      expect(find.text('example.com'), findsNothing);
    });

    testWidgets('signing in while the cache is still being cleared waits for '
        'the clear before the account touches its store', (tester) async {
      h = Harness(initialState: Harness.signedIn);
      h.clearGate = Completer<void>();
      await h.pumpApp(tester);

      await _tapSignOut(h, tester);
      expect(h.clearCacheCalls, 1);
      h.auth.emit(Harness.signedIn);
      await h.settle(tester);

      expect(find.byKey(const ValueKey('splash')), findsOneWidget);
      expect(h.factoryCalls, ['test-uid']);

      h.clearGate!.complete();
      await h.settle(tester);

      expect(find.byType(BookmarkListScreen), findsOneWidget);
      expect(h.factoryCalls, ['test-uid', 'test-uid']);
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

/// Signs out through the overflow menu, as the user does.
Future<void> _tapSignOut(Harness h, WidgetTester tester) async {
  await tester.tap(find.byTooltip('More options'));
  await h.settle(tester);
  await tester.tap(find.text('Sign out'));
  await h.settle(tester);
}
