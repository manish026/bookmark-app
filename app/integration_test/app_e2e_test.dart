// End-to-end tests: the real app composition (BookmarkApp, real
// FirestoreBookmarkRepository, real LocalBookmarkRepository guest store,
// real HttpMetadataFetcher over a fake HTTP client, real SharedPreferences
// queue and prompt state) against the Firebase Auth and Firestore emulators.
// Run with tool/e2e.sh.

import 'dart:async';
import 'dart:convert';

import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:features_auth/features_auth.dart' show SignInScreen;
import 'package:features_bookmarks/features_bookmarks.dart'
    show tagLimitMessage;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/emulator_rest.dart';
import 'support/fakes.dart';
import 'support/harness.dart';

/// Golden request of the Swift share extension (case "normal" of
/// native/BookmarkShareCore/Tests/Fixtures/generated/rest_requests.json),
/// verbatim apart from the placeholders.
const _goldenCommitBody =
    '{"writes":[{"currentDocument":{"exists":false},"update":{"fields":'
    '{"metadataAttempts":{"integerValue":"0"},'
    '"metadataStatus":{"stringValue":"pending"},'
    '"normalizedUrl":{"stringValue":"https://example.com/articles/1?a=1&b=2"},'
    '"savedFrom":{"stringValue":"share"},'
    '"schemaVersion":{"integerValue":"1"},'
    '"source":{"stringValue":"web"},'
    '"status":{"stringValue":"unread"},'
    '"url":{"stringValue":"https://example.com/articles/1?b=2&a=1"}},'
    '"name":"projects/demo-bookmark/databases/(default)/documents/users/'
    'UID_PLACEHOLDER/bookmarks/'
    'd8d4274fcac4a331a43dbd99b3370b6e05aa59d30b51d93f47e1243f83294cbc"},'
    '"updateTransforms":[{"fieldPath":"createdAt","setToServerValue":'
    '"REQUEST_TIME"},{"fieldPath":"updatedAt","setToServerValue":'
    '"REQUEST_TIME"}]}]}';
const _goldenId =
    'd8d4274fcac4a331a43dbd99b3370b6e05aa59d30b51d93f47e1243f83294cbc';

const _emptyTitle = 'Save links from anywhere';
const _promptTitle = 'Keep your links safe and on all your devices';

/// Ids of [uid]'s bookmarks in this device's Firestore cache; empty if the
/// cache cannot serve the query.
Future<Set<String>> cachedIds(FirebaseFirestore firestore, String uid) async {
  try {
    final snap = await firestore
        .collection('users/$uid/bookmarks')
        .get(const GetOptions(source: Source.cache));
    return {for (final d in snap.docs) d.id};
  } on FirebaseException {
    return {};
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUpAll(initFirebaseForEmulators);

  Future<void> start(WidgetTester tester, {bool prompt = false}) async {
    h = await Harness.create(prompt: prompt);
    addTearDown(() => h.dispose(tester));
    await h.pumpApp(tester);
  }

  /// Polls [uid]'s document [id] in the emulator until [test] holds.
  Future<Map<String, Object?>> serverDoc(
    WidgetTester tester,
    String uid,
    String id,
    bool Function(Map<String, Object?> doc) test, {
    required String reason,
  }) => eventually(tester, () async {
    final doc = await h.rest.bookmark(uid, id);
    return doc != null && test(doc) ? doc : null;
  }, reason: reason);

  testWidgets('a first run: the guest list with the 3-step guide, no '
      'sign-in screen, nothing in Firestore', (tester) async {
    await start(tester);

    await waitFor(tester, find.text(_emptyTitle).hitTestable());
    expect(find.text('Open any app'), findsOneWidget);
    expect(find.text('Tap Share'), findsOneWidget);
    expect(find.text('Pick Bookmarks'), findsOneWidget);
    expect(find.text('Paste a link'), findsOneWidget);
    expect(find.text('Add'), findsOneWidget);
    expect(find.byType(SignInScreen), findsNothing);
    expect(find.text('Continue with Google'), findsNothing);

    // Give the app time to do anything it might do on its own.
    await pumpFor(tester, const Duration(seconds: 3));
    expect(await h.rest.countAllBookmarks(), 0);
    expect(h.factoryCalls, isEmpty);
  });

  testWidgets('b guest Add: card at once, details fill in, then the soft '
      'sign-in prompt once; "Not now" sticks', (tester) async {
    await start(tester, prompt: true);
    const raw = 'https://E2E-Guest.example.org/articles/42/?utm_source=x#top';
    const normalized = 'https://e2e-guest.example.org/articles/42';
    final page = CannedPage(
      title: 'The Guest Article',
      description: 'Saved without an account',
      siteName: 'E2E Times',
    )..gate = Completer<void>();
    h.web.pages[normalized] = page;
    await waitFor(tester, find.text(_emptyTitle).hitTestable());

    await h.addViaUi(tester, raw);

    // In the list before metadata: the pending card with the host and
    // "Fetching article…".
    await waitFor(tester, find.text('e2e-guest.example.org'));
    expect(find.byKey(const ValueKey('pending-card')), findsOneWidget);
    expect(find.text('Fetching article…'), findsOneWidget);
    final pending = (await h.localBookmarks()).single;
    expect(pending.url, raw);
    expect(pending.normalizedUrl, normalized);
    expect(pending.metadataStatus, MetadataStatus.pending);
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.text(_promptTitle), findsNothing);

    page.gate!.complete();
    await waitFor(tester, find.text('The Guest Article'));
    await waitFor(tester, find.text(_promptTitle));
    // The card shows the site name; the description is stored, not shown.
    expect(find.text('E2E Times'), findsOneWidget);
    expect(find.text('Fetching article…'), findsNothing);
    expect(find.text('Saved without an account'), findsNothing);
    final enriched = (await h.localBookmarks()).single;
    expect(enriched.title, 'The Guest Article');
    expect(enriched.description, 'Saved without an account');
    expect(enriched.siteName, 'E2E Times');
    expect(enriched.metadataStatus, MetadataStatus.complete);

    await tapWhenReady(tester, find.text('Not now'));
    await waitForAbsent(tester, find.text(_promptTitle));
    expect((await h.prompts.load()).promptsShown, 1);

    const second = 'https://e2e-guest.example.org/second';
    h.web.pages[second] = CannedPage(title: 'Second Guest Save');
    await h.addViaUi(tester, second);
    await waitFor(tester, find.text('Second Guest Save'));
    await pumpFor(tester, const Duration(seconds: 2));
    expect(find.text(_promptTitle), findsNothing);
    expect((await h.prompts.load()).promptsShown, 1);
    expect(await h.rest.countAllBookmarks(), 0);
    expect(h.factoryCalls, isEmpty);
  });

  testWidgets('c guest share is saved locally at once', (tester) async {
    await start(tester);
    const raw = 'https://e2e-share.example.org/story?id=3&fbclid=abc';
    const normalized = 'https://e2e-share.example.org/story?id=3';
    h.web.pages[normalized] = CannedPage(
      title: 'Shared As Guest',
      description: 'desc',
    );
    await waitFor(tester, find.text(_emptyTitle).hitTestable());

    h.shares.push(raw);

    await waitFor(tester, find.text('Saved to Bookmarks'));
    await waitFor(tester, find.text('Shared As Guest'));
    final saved = (await h.localBookmarks()).single;
    expect(saved.url, raw);
    expect(saved.savedFrom, SavedFrom.share);
    expect(await h.queue.entriesFor(guestUid), isEmpty);
    expect(await h.rest.countAllBookmarks(), 0);
  });

  testWidgets('d guest mode never touches Firestore', (tester) async {
    await start(tester);
    const added = 'https://e2e-local.example.org/added';
    const shared = 'https://e2e-local.example.org/shared';
    h.web.pages[added] = CannedPage(title: 'Local Added');
    h.web.pages[shared] = CannedPage(title: 'Local Shared');
    await waitFor(tester, find.text(_emptyTitle).hitTestable());

    await h.addViaUi(tester, added);
    await waitFor(tester, find.text('Local Added'));
    await waitForAddSheetClosed(tester);
    h.shares.push(shared);
    await waitFor(tester, find.text('Local Shared'));

    await tester.drag(
      find.ancestor(
        of: find.text('Local Added'),
        matching: find.byType(Dismissible),
      ),
      const Offset(-600, 0),
    );
    await waitFor(tester, find.text('Removed'));
    await waitForAbsent(tester, find.text('Local Added'));
    await tapWhenReady(tester, find.text('Undo'));
    await waitFor(tester, find.text('Local Added'));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpFor(tester, const Duration(seconds: 3));

    expect((await h.localBookmarks()).map((b) => b.url).toSet(), {
      added,
      shared,
    });
    expect(await h.rest.countAllBookmarks(), 0);
    expect(h.factoryCalls, isEmpty);
  });

  testWidgets('e sign-in uploads the guest links once with their createdAt '
      'and empties the guest store', (tester) async {
    await start(tester, prompt: true);
    final user = await h.createUser('migrate');
    const first = 'https://e2e-migrate.example.org/one';
    const second = 'https://e2e-migrate.example.org/two';
    h.web.pages[first] = CannedPage(title: 'Guest Link One');
    h.web.pages[second] = CannedPage(title: 'Guest Link Two');
    await waitFor(tester, find.text(_emptyTitle).hitTestable());

    await h.addViaUi(tester, first);
    await waitFor(tester, find.text('Guest Link One'));
    h.shares.push(second);
    await waitFor(tester, find.text('Guest Link Two'));
    final before = {for (final b in await h.localBookmarks()) b.id: b};
    expect(before, hasLength(2));
    expect(await h.rest.countAllBookmarks(), 0);

    // Accept the soft prompt, then sign in on the sheet.
    await waitFor(tester, find.text(_promptTitle));
    await tapWhenReady(tester, find.text('Continue with Google'));
    await h.signInFromSheet(tester, user);

    await waitFor(tester, find.text('Added 2 saved links to your account'));
    final docs = await eventually(tester, () async {
      final d = await h.rest.bookmarksOf(user.uid);
      return d.length == 2 ? d : null;
    }, reason: 'guest links never reached the account');
    expect(docs.keys.toSet(), before.keys.toSet());
    for (final MapEntry(key: id, value: doc) in docs.entries) {
      expect(
        (doc['createdAt']! as TimestampString).dateTime,
        before[id]!.createdAt.toUtc(),
        reason: 'createdAt of $id is kept',
      );
      expect(doc['url'], before[id]!.url);
      expect(doc['title'], before[id]!.title);
    }
    expect(await h.localBookmarks(), isEmpty);
    expect(find.text('Guest Link One'), findsOneWidget);
    expect(find.text('Guest Link Two'), findsOneWidget);
    expect(await h.rest.countAllBookmarks(), 2);

    // Exactly once: a later session start uploads nothing again (and says
    // nothing; wait for the first message to leave so a new one would show).
    await waitForAbsent(tester, find.textContaining('to your account'));
    await h.tapSignOut(tester);
    await h.waitForGuest(tester);
    expect(find.text(_emptyTitle), findsOneWidget);
    await h.signInViaUi(tester, user);
    await waitFor(tester, find.text('Guest Link One'));
    await pumpFor(tester, const Duration(seconds: 3));
    final after = await h.rest.bookmarksOf(user.uid);
    expect(after.keys.toSet(), docs.keys.toSet());
    for (final id in docs.keys) {
      expect(after[id]!['updatedAt'], docs[id]!['updatedAt']);
    }
    expect(find.textContaining('to your account'), findsNothing);
  });

  testWidgets('f second device: extension REST write appears live, enriched', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('device2');
    h.web.pages['https://example.com/articles/1?a=1&b=2'] = CannedPage(
      title: 'Golden Article',
      description: 'Written by the share extension',
    );

    await h.signInViaUi(tester, user);
    await waitFor(tester, find.text(_emptyTitle));

    final body = _goldenCommitBody.replaceAll('UID_PLACEHOLDER', user.uid);
    final response = await h.rest.commit(body, await h.auth.idToken());
    expect(response.statusCode, 200, reason: response.body);
    expect(idFor('https://example.com/articles/1?a=1&b=2'), _goldenId);

    await waitFor(tester, find.text('Golden Article'));
    final doc = await eventually(tester, () async {
      final d = await h.rest.bookmark(user.uid, _goldenId);
      return d?['metadataStatus'] == 'complete' ? d : null;
    }, reason: 'the extension-written document was never enriched');
    expect(doc['title'], 'Golden Article');
    expect(doc['description'], 'Written by the share extension');
    expect(doc['url'], 'https://example.com/articles/1?b=2&a=1');
    expect(doc['savedFrom'], 'share');
    expect(doc['metadataAttempts'], 1);
    expect((await h.rest.bookmarksOf(user.uid)).keys, [_goldenId]);
  });

  testWidgets('g duplicate save with tracking params keeps one document', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('dup');
    const first = 'https://e2e-dup.example.org/post?id=7';
    const again =
        'https://E2E-DUP.example.org/post/?utm_source=newsletter&id=7'
        '&utm_medium=email#comments';
    const normalized = 'https://e2e-dup.example.org/post?id=7';
    h.web.pages[normalized] = CannedPage(title: 'Dedupe Me', description: 'd');
    final id = idFor(normalized);

    await h.signInViaUi(tester, user);
    await h.addViaUi(tester, first);
    await waitFor(tester, find.text('Dedupe Me'));
    await waitForAddSheetClosed(tester);
    final original = (await h.rest.bookmark(user.uid, id))!;
    expect(original['savedFrom'], 'add');
    expect(original['metadataStatus'], 'complete');

    // Firestore timestamps have microsecond precision; make sure a re-save
    // would visibly change createdAt if it overwrote the document.
    await pumpFor(tester, const Duration(milliseconds: 1500));
    h.shares.push(again);
    await waitFor(tester, find.text('Saved to Bookmarks'));
    await pumpFor(tester, const Duration(seconds: 2));

    final docs = await h.rest.bookmarksOf(user.uid);
    expect(docs.keys, [id]);
    final after = docs[id]!;
    expect(after['createdAt'], original['createdAt']);
    expect(after['url'], first, reason: 'the first-saved URL is kept');
    expect(after['title'], 'Dedupe Me');
    expect(
      (after['updatedAt']! as TimestampString).dateTime.isAfter(
        (original['updatedAt']! as TimestampString).dateTime,
      ),
      isTrue,
      reason: 're-save bumps updatedAt only',
    );
    expect(find.text('Dedupe Me'), findsOneWidget);
  });

  testWidgets('h swipe to delete, then undo restores', (tester) async {
    await start(tester);
    final user = await h.createUser('undo');
    const url = 'https://e2e-undo.example.org/keep';
    h.web.pages[url] = CannedPage(title: 'Swipe Me Away', description: 'd');
    final id = idFor(url);

    await h.signInViaUi(tester, user);
    await h.addViaUi(tester, url);
    await waitFor(tester, find.text('Swipe Me Away'));
    await waitForAddSheetClosed(tester);
    final original = (await h.rest.bookmark(user.uid, id))!;

    await tester.drag(find.byType(Dismissible), const Offset(-600, 0));
    await waitFor(tester, find.text('Removed'));
    await waitForAbsent(tester, find.text('Swipe Me Away'));
    await eventually(
      tester,
      () async => await h.rest.bookmark(user.uid, id) == null ? true : null,
      reason: 'document was not deleted in the emulator',
    );

    await tapWhenReady(tester, find.text('Undo'));
    await waitFor(tester, find.text('Swipe Me Away'));
    final restored = await eventually(
      tester,
      () => h.rest.bookmark(user.uid, id),
      reason: 'document was not restored in the emulator',
    );
    expect(restored['createdAt'], original['createdAt']);
    expect(restored['title'], 'Swipe Me Away');
    expect(restored['url'], url);
    expect(find.text('Swipe Me Away'), findsOneWidget);
  });

  testWidgets(
    'i sign-out returns to the guest list; another account gets nothing; an '
    'unsynced item waits for its owner',
    (tester) async {
      await start(tester);
      final firestore = FirebaseFirestore.instance;
      addTearDown(firestore.enableNetwork);
      final alice = await h.createUser('alice');
      final bob = await h.createUser('bob');
      const url = 'https://e2e-unsynced.example.org/offline-save';
      const offlineAdd = 'https://e2e-unsynced.example.org/offline-add';
      const aliceOwn = 'https://e2e-unsynced.example.org/alice-synced';
      h.web.pages[url] = CannedPage(title: 'Saved Offline', description: 'd');
      h.web.pages[offlineAdd] = CannedPage(title: 'Added Offline');
      h.web.pages[aliceOwn] = CannedPage(title: 'Alice Synced');

      await h.signInViaUi(tester, alice);
      await h.addViaUi(tester, aliceOwn);
      await waitFor(tester, find.text('Alice Synced'));
      await waitForAddSheetClosed(tester);
      await eventually(
        tester,
        () => h.rest.bookmark(alice.uid, idFor(aliceOwn)),
        reason: "Alice's own link never reached Firestore",
      );

      // The server becomes unreachable: a save made now exists only in
      // Firestore's local cache (a pending write).
      await firestore.disableNetwork();
      await h.addViaUi(tester, offlineAdd);
      await waitFor(tester, find.text('Added Offline'));
      await waitForAddSheetClosed(tester);

      // The iOS share extension could not reach Firestore and left a link in
      // the App Group inbox, tagged with Alice's uid (design 6.4). The
      // native side of the two-phase drain is simulated; it delivers once.
      var inbox = <Map<String, Object?>>[
        {
          'url': url,
          'queuedAt': DateTime.now().millisecondsSinceEpoch,
          'uid': alice.uid,
        },
      ];
      final committed = <String>[];
      const channel = MethodChannel(
        SharedPreferencesPendingQueue.inboxChannelName,
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'drainBegin':
            final items = inbox;
            inbox = [];
            return {'token': 't${committed.length}', 'items': items};
          case 'drainCommit':
            committed.add((call.arguments as Map)['token'] as String);
            return null;
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      // The warning counts the real unsynced items: the pending write plus
      // the drained inbox link.
      await h.tapSignOut(tester);
      await waitFor(tester, find.text('Unsynced links'));
      expect(
        find.textContaining("2 changes haven't synced yet"),
        findsOneWidget,
      );
      expect(
        find.textContaining('Your synced links stay in your account'),
        findsOneWidget,
      );
      expect(committed, isNotEmpty, reason: 'inbox drain was committed');
      await tapWhenReady(tester, find.text('Sign out anyway'));
      await h.waitForGuest(tester);
      // The cache clear really happened: nothing of Alice's is left in the
      // device's cache, not even her synced link (a clear that silently
      // failed leaves it there). Read only after the clear finished, so the
      // read itself cannot restart Firestore in the middle of it.
      await pumpUntil(
        tester,
        () => h.cacheClears == 1,
        reason: 'the cache clear never finished',
      );
      expect(await cachedIds(firestore, alice.uid), isEmpty);

      // Back in guest mode: the empty local list, not Alice's data. The
      // guest list may need a moment to load after the cache clear.
      await waitFor(tester, find.text(_emptyTitle));
      expect(find.text(_emptyTitle), findsOneWidget);
      expect(find.text('Alice Synced'), findsNothing);
      expect(find.text('Added Offline'), findsNothing);
      expect(find.byType(SignInScreen), findsNothing);
      expect(await h.localBookmarks(), isEmpty);
      // The pending write was copied into the queue, tagged to Alice,
      // before the cache (and with it the pending write) was cleared.
      final queued = {
        for (final e in await h.queue.entriesFor(alice.uid))
          if (e.uid == alice.uid) e.url,
      };
      expect(queued, {url, offlineAdd});
      expect(await h.queue.countFor(alice.uid), 2);
      expect((await h.rest.bookmarksOf(alice.uid)).keys, [idFor(aliceOwn)]);

      // Bob signs in on the same device: nothing of Alice's reaches him.
      await h.signInViaUi(tester, bob);
      await firestore.enableNetwork();
      await waitFor(tester, find.text(_emptyTitle));
      await pumpFor(tester, const Duration(seconds: 3));
      expect(find.text('Saved Offline'), findsNothing);
      expect(find.text('Added Offline'), findsNothing);
      expect(find.text('Alice Synced'), findsNothing);
      expect(await h.rest.bookmarksOf(bob.uid), isEmpty);
      expect(await h.queue.countFor(alice.uid), 2);
      expect((await h.rest.bookmarksOf(alice.uid)).keys, [
        idFor(aliceOwn),
      ], reason: 'the cleared pending write must not resurface by itself');

      await h.tapSignOut(tester);
      await h.waitForGuest(tester);
      expect(find.text('Unsynced links'), findsNothing);

      // Alice signs back in: both links are flushed into her account.
      await h.signInViaUi(tester, alice);
      await waitFor(tester, find.text('Saved Offline'));
      await waitFor(tester, find.text('Added Offline'));
      await eventually(tester, () async {
        final docs = await h.rest.bookmarksOf(alice.uid);
        return docs.length == 3 ? docs : null;
      }, reason: "Alice's queued links never reached Firestore");
      final docs = await h.rest.bookmarksOf(alice.uid);
      expect(docs.keys.toSet(), {
        idFor(url),
        idFor(offlineAdd),
        idFor(aliceOwn),
      });
      expect(docs[idFor(url)]!['savedFrom'], 'share');
      expect(await h.rest.bookmarksOf(bob.uid), isEmpty);
      expect(await h.queue.countFor(alice.uid), 0);
    },
  );

  testWidgets('j sign out, then sign in again in the same app session', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('again');
    const url = 'https://e2e-again.example.org/after';
    h.web.pages[url] = CannedPage(title: 'Saved After Re-Sign-In');

    await h.signInViaUi(tester, user);
    await h.tapSignOut(tester);
    await h.waitForGuest(tester);
    expect(find.text('Unsynced links'), findsNothing);
    expect(find.text(_emptyTitle), findsOneWidget);

    await h.signInViaUi(tester, user);
    expect(tester.takeException(), isNull);
    expect(find.text('Bookmarks'), findsOneWidget);

    // The re-created session works end to end.
    await h.addViaUi(tester, url);
    await waitFor(tester, find.text('Saved After Re-Sign-In'));
    await eventually(
      tester,
      () => h.rest.bookmark(user.uid, idFor(url)),
      reason: 'save after re-sign-in never reached Firestore',
    );
    expect(h.factoryCalls, [user.uid, user.uid]);
  });

  testWidgets('k security: user A cannot read user B over REST', (
    tester,
  ) async {
    await start(tester);
    final alice = await h.createUser('sec-a');
    final bob = await h.createUser('sec-b');
    final bobBody = _goldenCommitBody.replaceAll('UID_PLACEHOLDER', bob.uid);
    final mallory = await h.rest.signUp(
      'sec-m-${DateTime.now().microsecondsSinceEpoch}@e2e.test',
      'e2e-password',
    );
    // Another account's token cannot write into Bob's collection either.
    final forged = await h.rest.commit(bobBody, mallory.idToken);
    expect(forged.statusCode, 403, reason: forged.body);

    // Bob's data exists (written as Bob, with rules applied).
    h.web.pages['https://example.com/articles/1?a=1&b=2'] = CannedPage(
      title: 'Bob Private',
    );
    await h.signInViaUi(tester, bob);
    final ownWrite = await h.rest.commit(bobBody, await h.auth.idToken());
    expect(ownWrite.statusCode, 200, reason: ownWrite.body);
    await waitFor(tester, find.text('Bob Private'));
    await h.tapSignOut(tester);
    await h.waitForGuest(tester);

    // Now signed in as Alice in the app.
    await h.signInViaUi(tester, alice);
    final aliceToken = await h.auth.idToken();

    final list = await h.rest.readAs(aliceToken, bob.uid);
    expect(list.statusCode, 403, reason: list.body);
    expect(
      jsonDecode(list.body),
      containsPair('error', isA<Map<String, Object?>>()),
    );
    final single = await h.rest.readAs(aliceToken, bob.uid, docId: _goldenId);
    expect(single.statusCode, 403, reason: single.body);

    // Control: Alice can read her own (empty) collection with the same token.
    final own = await h.rest.readAs(aliceToken, alice.uid);
    expect(own.statusCode, 200, reason: own.body);
    // And Bob's document is still there.
    expect((await h.rest.bookmarksOf(bob.uid)).keys, [_goldenId]);
    expect(find.text('Bob Private'), findsNothing);
  });

  testWidgets('l an account signed out by an auth error keeps its unsent '
      "save through another account's confirmed sign-out, and it uploads "
      'when it returns', (tester) async {
    await start(tester);
    final firestore = FirebaseFirestore.instance;
    addTearDown(firestore.enableNetwork);
    final alice = await h.createUser('revoked-a');
    final bob = await h.createUser('other-b');
    const unsent = 'https://e2e-revoked.example.org/unsent';
    h.web.pages[unsent] = CannedPage(title: 'Unsent While Revoked');

    await h.signInViaUi(tester, alice);
    await firestore.disableNetwork();
    await h.addViaUi(tester, unsent);
    await waitFor(tester, find.text('Unsent While Revoked'));
    await waitForAddSheetClosed(tester);

    // Not a sign-out the user confirmed (token revoked, auth error).
    await FirebaseAuth.instance.signOut();
    await h.waitForGuest(tester);
    final marked = await eventually(tester, () async {
      final uids = await h.unsyncedAccounts.load();
      return uids.contains(alice.uid) ? uids : null;
    }, reason: 'the unconfirmed sign-out was not recorded');
    expect(marked, {alice.uid});
    expect(h.cacheClears, 0);

    // Bob signs in and out on the same device, with nothing unsynced.
    await firestore.enableNetwork();
    await h.signInViaUi(tester, bob);
    await h.tapSignOut(tester);
    await h.waitForGuest(tester);
    expect(find.text('Unsynced links'), findsNothing);
    expect(h.cacheClears, 0, reason: "Alice's unsent write is in the cache");
    expect(await h.unsyncedAccounts.load(), {alice.uid});
    expect(await h.rest.bookmark(alice.uid, idFor(unsent)), isNull);

    // Alice returns: Firestore sends her kept write; the mark goes.
    await h.signInViaUi(tester, alice);
    final doc = await eventually(
      tester,
      () => h.rest.bookmark(alice.uid, idFor(unsent)),
      reason: "Alice's unsent write never reached Firestore",
    );
    expect(doc['url'], unsent);
    await eventually(tester, () async {
      final uids = await h.unsyncedAccounts.load();
      return uids.isEmpty ? true : null;
    }, reason: "Alice's mark was never removed");
    expect(await h.rest.bookmarksOf(bob.uid), isEmpty);

    // With no account marked, a confirmed sign-out clears the cache again.
    await h.tapSignOut(tester);
    await h.waitForGuest(tester);
    await pumpUntil(tester, () => h.cacheClears == 1, reason: 'no clear');
  });

  testWidgets('m favourite: the star puts a link under Favorites and sets '
      'isFavorite in Firestore; un-favouriting removes both', (tester) async {
    await start(tester);
    final user = await h.createUser('fav');
    const url = 'https://e2e-fav.example.org/star';
    const other = 'https://e2e-fav.example.org/plain';
    h.web.pages[url] = CannedPage(title: 'Star Me');
    h.web.pages[other] = CannedPage(title: 'Not A Favourite');
    final id = idFor(url);

    await h.signInViaUi(tester, user);
    await h.addAndWait(tester, other, 'Not A Favourite');
    await h.addAndWait(tester, url, 'Star Me');
    await selectTab(tester, 'Favorites');
    await waitFor(tester, find.text('No favorites yet'));
    expect(find.text('Star Me'), findsNothing);

    await selectTab(tester, 'Library');
    await tapInCard(tester, 'Star Me', 'Favorite');
    await waitFor(tester, inCard('Star Me', 'Unfavorite'));
    final starred = await serverDoc(
      tester,
      user.uid,
      id,
      (d) => d['isFavorite'] == true,
      reason: 'isFavorite never reached Firestore',
    );
    expect(starred['title'], 'Star Me');
    expect(
      (await h.rest.bookmark(
        user.uid,
        idFor(other),
      ))!.containsKey('isFavorite'),
      isFalse,
    );

    await selectTab(tester, 'Favorites');
    await waitFor(tester, find.text('Star Me'));
    expect(find.text('Not A Favourite'), findsNothing);
    expect(find.text('No favorites yet'), findsNothing);

    await tapInCard(tester, 'Star Me', 'Unfavorite');
    await waitForAbsent(tester, find.text('Star Me'));
    await waitFor(tester, find.text('No favorites yet'));
    final cleared = await serverDoc(
      tester,
      user.uid,
      id,
      (d) => !d.containsKey('isFavorite'),
      reason: 'un-favouriting never reached Firestore',
    );
    expect(cleared['createdAt'], starred['createdAt']);
    await selectTab(tester, 'Library');
    await waitFor(tester, inCard('Star Me', 'Favorite'));
  });

  testWidgets('n archive leaves Library and Unread for Archive (status '
      'archived in Firestore); unarchive returns it to Unread', (tester) async {
    await start(tester);
    final user = await h.createUser('archive');
    const url = 'https://e2e-archive.example.org/old';
    const stays = 'https://e2e-archive.example.org/new';
    h.web.pages[url] = CannedPage(title: 'Archive Me');
    h.web.pages[stays] = CannedPage(title: 'Stays In Inbox');
    final id = idFor(url);

    await h.signInViaUi(tester, user);
    await h.addAndWait(tester, url, 'Archive Me');
    await h.addAndWait(tester, stays, 'Stays In Inbox');
    final original = (await h.rest.bookmark(user.uid, id))!;
    expect(original['status'], 'unread');
    await waitFor(tester, find.text('2 unread'));
    await selectTab(tester, 'Archive');
    await waitFor(tester, find.text('Nothing archived yet'));

    await selectTab(tester, 'Library');
    await tapInCard(tester, 'Archive Me', 'Archive');
    await waitForAbsent(tester, find.text('Archive Me'));
    expect(find.text('Stays In Inbox'), findsOneWidget);
    await waitFor(tester, find.text('1 unread'));
    final archived = await serverDoc(
      tester,
      user.uid,
      id,
      (d) => d['status'] == 'archived',
      reason: 'the archive never reached Firestore',
    );
    expect(archived['createdAt'], original['createdAt']);
    expect(archived['title'], 'Archive Me');

    await selectTab(tester, 'Unread');
    await waitFor(tester, find.text('Stays In Inbox'));
    expect(find.text('Archive Me'), findsNothing);

    await selectTab(tester, 'Archive');
    await waitFor(tester, find.text('Archive Me'));
    expect(find.text('Stays In Inbox'), findsNothing);
    await tapInCard(tester, 'Archive Me', 'Unarchive');
    await waitForAbsent(tester, find.text('Archive Me'));
    await waitFor(tester, find.text('Nothing archived yet'));
    await serverDoc(
      tester,
      user.uid,
      id,
      (d) => d['status'] == 'unread',
      reason: 'the unarchive never reached Firestore',
    );

    await selectTab(tester, 'Unread');
    await waitFor(tester, find.text('Archive Me'));
    expect(find.text('Stays In Inbox'), findsOneWidget);
    expect(find.text('2 unread'), findsOneWidget);
  });

  testWidgets('o tags: the editor normalises, drops duplicates and refuses '
      'a 21st tag; chips on the card, counts on Tags, a tag filters the '
      'library, the list is in Firestore', (tester) async {
    await start(tester);
    final user = await h.createUser('tags');
    const many = 'https://e2e-tags.example.org/many';
    const once = 'https://e2e-tags.example.org/once';
    const none = 'https://e2e-tags.example.org/none';
    h.web.pages[many] = CannedPage(title: 'Tagged Twenty');
    h.web.pages[once] = CannedPage(title: 'Tagged Once');
    h.web.pages[none] = CannedPage(title: 'Never Tagged');
    final filler = [for (var i = 1; i <= 18; i++) 't$i'];

    await h.signInViaUi(tester, user);
    await h.addAndWait(tester, none, 'Never Tagged');
    await h.addAndWait(tester, once, 'Tagged Once');
    await h.addAndWait(tester, many, 'Tagged Twenty');

    Finder chip(String tag) => find.byKey(ValueKey('tag-chip:$tag'));
    final field = find.byKey(const ValueKey('tag-field'));
    String fieldText() => tester.widget<TextField>(field).controller!.text;

    await openTagEditor(tester, 'Tagged Twenty');
    expect(find.text('No tags on this link yet.'), findsOneWidget);
    await addTagInEditor(tester, '#Reading ');
    await waitFor(tester, chip('reading'));
    expect(find.text('#reading'), findsOneWidget);
    expect(find.text('1/20'), findsOneWidget);
    expect(fieldText(), isEmpty);

    // Duplicates in any spelling are dropped without an error.
    await addTagInEditor(tester, 'READING');
    await addTagInEditor(tester, 'Work, #reading');
    await waitFor(tester, chip('work'));
    expect(chip('reading'), findsOneWidget);
    expect(find.text('2/20'), findsOneWidget);
    expect(find.text(tagLimitMessage), findsNothing);

    await addTagInEditor(tester, filler.join(','));
    await waitFor(tester, find.text('20/20'));
    for (final t in filler) {
      expect(chip(t), findsOneWidget);
    }

    // The 21st is refused with the limit message and not added.
    await addTagInEditor(tester, 'one-too-many');
    await waitFor(tester, find.text(tagLimitMessage));
    expect(tagLimitMessage, contains('20 per link'));
    expect(chip('one-too-many'), findsNothing);
    expect(find.text('20/20'), findsOneWidget);
    await tester.enterText(field, '');
    await tester.pump();
    await tapTagEditorDone(tester);

    final expected = ['reading', 'work', ...filler];
    final doc = await serverDoc(
      tester,
      user.uid,
      idFor(many),
      (d) => d['tags'] is List,
      reason: 'the tags never reached Firestore',
    );
    expect(doc['tags'], expected);
    Finder onCard(String title, String text) =>
        find.descendant(of: cardOf(title), matching: find.text(text));
    await waitFor(tester, onCard('Tagged Twenty', '#reading'));
    expect(onCard('Tagged Twenty', '#work'), findsOneWidget);
    expect(onCard('Tagged Twenty', '#t1'), findsOneWidget);
    expect(onCard('Tagged Twenty', '+17'), findsOneWidget);
    expect(onCard('Tagged Twenty', '#t2'), findsNothing);

    // A second link takes an existing tag from the suggestions.
    await openTagEditor(tester, 'Tagged Once');
    await tapWhenReady(
      tester,
      find.byKey(const ValueKey('tag-suggestion:reading')),
    );
    await waitFor(tester, chip('reading'));
    await tapTagEditorDone(tester);
    await serverDoc(
      tester,
      user.uid,
      idFor(once),
      (d) => d['tags'] is List,
      reason: 'the suggested tag never reached Firestore',
    ).then((d) => expect(d['tags'], ['reading']));
    expect(
      (await h.rest.bookmark(user.uid, idFor(none)))!.containsKey('tags'),
      isFalse,
    );
    await waitFor(tester, onCard('Tagged Once', '#reading'));

    // The Tags tab counts per tag.
    await selectTab(tester, 'Tags');
    Finder tagCount(String tag, String count) => find.descendant(
      of: find.byKey(ValueKey('tag:$tag')),
      matching: find.text(count),
    );
    await waitFor(tester, tagCount('reading', '2'));
    expect(tagCount('work', '1'), findsOneWidget);
    expect(tagCount('t18', '1'), findsOneWidget);
    expect(find.byKey(const ValueKey('tag:one-too-many')), findsNothing);

    // Tapping a tag filters the library by it.
    await tapWhenReady(tester, find.byKey(const ValueKey('tag:reading')));
    await waitFor(tester, sectionTitle('Inbox'));
    await waitFor(tester, find.text('tag: reading'));
    await waitForListed(tester, {'Tagged Twenty', 'Tagged Once'});
    await tapWhenReady(tester, find.byTooltip('Remove tag filter'));
    await waitForListed(tester, {
      'Tagged Twenty',
      'Tagged Once',
      'Never Tagged',
    });
    expect(find.text('tag: reading'), findsNothing);
  });

  testWidgets('p search matches titles and tags; clearing restores the list', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('search');
    const byTitle = 'https://e2e-search.example.org/one';
    const byTag = 'https://e2e-search.example.org/two';
    const neither = 'https://e2e-search.example.org/three';
    h.web.pages[byTitle] = CannedPage(title: 'Learning Rust Today');
    h.web.pages[byTag] = CannedPage(title: 'Systems Notes');
    h.web.pages[neither] = CannedPage(title: 'Bread Baking');

    await h.signInViaUi(tester, user);
    await h.addAndWait(tester, neither, 'Bread Baking');
    await h.addAndWait(tester, byTitle, 'Learning Rust Today');
    await h.addAndWait(tester, byTag, 'Systems Notes');
    await h.editTags(tester, 'Systems Notes', ['Rust']);
    await waitFor(tester, find.text('#rust'));

    await tapWhenReady(tester, find.byTooltip('Search'));
    final search = find.byKey(const ValueKey('search-field'));
    await waitFor(tester, search.hitTestable());
    await tester.enterText(search, 'RUST');
    await tester.pump();
    await waitForListed(tester, {'Learning Rust Today', 'Systems Notes'});

    // Every term must match (here one in the title, one in a tag).
    await tester.enterText(search, 'rust systems');
    await tester.pump();
    await waitForListed(tester, {'Systems Notes'});

    await tester.enterText(search, 'no-such-term');
    await tester.pump();
    await waitFor(tester, find.text('No links match'));
    expect(find.text('Systems Notes'), findsNothing);

    await tapWhenReady(tester, find.byTooltip('Clear search'));
    await waitForListed(tester, {
      'Bread Baking',
      'Learning Rust Today',
      'Systems Notes',
    });
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await tapWhenReady(tester, find.byTooltip('Close search'));
    await waitFor(tester, find.byTooltip('Search'));
    expect(search, findsNothing);
  });

  testWidgets('q source chips: a source chip filters, tapping it again '
      'returns to All', (tester) async {
    await start(tester);
    final user = await h.createUser('sources');
    const web = 'https://e2e-src.example.org/page';
    const substack = 'https://e2e-writer.substack.com/p/essay';
    h.web.pages[web] = CannedPage(title: 'Plain Web Page');
    h.web.pages[substack] = CannedPage(title: 'Substack Essay');
    Finder chip(String label) => find.byKey(ValueKey('filter-chip:$label'));
    // A chip's icon changes with a 150 ms switch animation; tap at a human
    // pace, after it settled. (Re-selecting 'All' while its check mark is
    // still fading out trips AnimatedSwitcher's duplicate-key assertion in
    // debug builds, a framework limit of its default transition.)
    Future<void> tapChip(String label) async {
      await tapWhenReady(tester, chip(label));
      await pumpFor(tester, const Duration(milliseconds: 400));
    }

    bool selected(String label) =>
        tester.widget<FilterChip>(chip(label)).selected;

    await h.signInViaUi(tester, user);
    await h.addAndWait(tester, web, 'Plain Web Page');
    await h.addAndWait(tester, substack, 'Substack Essay');
    final docs = await h.rest.bookmarksOf(user.uid);
    expect(docs[idFor(web)]!['source'], 'web');
    expect(docs[idFor(substack)]!['source'], 'substack');
    await waitFor(tester, chip('Substack'));
    expect(chip('Web'), findsOneWidget);
    expect(chip('YouTube'), findsNothing);
    expect(selected('All'), isTrue);

    await tapChip('Substack');
    await waitForAbsent(tester, find.text('Plain Web Page'));
    expect(find.text('Substack Essay'), findsOneWidget);
    expect(selected('Substack'), isTrue);
    expect(selected('All'), isFalse);

    await tapChip('Substack');
    await waitFor(tester, find.text('Plain Web Page'));
    expect(find.text('Substack Essay'), findsOneWidget);
    expect(selected('All'), isTrue);
    expect(selected('Substack'), isFalse);

    await tapChip('Web');
    await waitForAbsent(tester, find.text('Substack Essay'));
    expect(find.text('Plain Web Page'), findsOneWidget);
    await tapChip('All');
    await waitFor(tester, find.text('Substack Essay'));
    expect(find.text('Plain Web Page'), findsOneWidget);
    expect(selected('All'), isTrue);
  });

  testWidgets('r a guest favourite, tags and archive status move into the '
      'account with the one-time migration', (tester) async {
    await start(tester);
    final user = await h.createUser('carry');
    const fav = 'https://e2e-carry.example.org/fav';
    const arch = 'https://e2e-carry.example.org/arch';
    h.web.pages[fav] = CannedPage(title: 'Guest Favourite');
    h.web.pages[arch] = CannedPage(title: 'Guest Archived');
    await waitFor(tester, find.text(_emptyTitle).hitTestable());

    await h.addAndWait(tester, arch, 'Guest Archived');
    await h.addAndWait(tester, fav, 'Guest Favourite');
    await tapInCard(tester, 'Guest Favourite', 'Favorite');
    await waitFor(tester, inCard('Guest Favourite', 'Unfavorite'));
    await h.editTags(tester, 'Guest Favourite', ['Later', '#Reading']);
    await waitFor(tester, find.text('#later'));
    await tapInCard(tester, 'Guest Archived', 'Archive');
    await waitForAbsent(tester, find.text('Guest Archived'));

    final local = await eventually(tester, () async {
      final all = {for (final b in await h.localBookmarks()) b.id: b};
      final f = all[idFor(fav)];
      final a = all[idFor(arch)];
      return f != null &&
              f.isFavorite &&
              f.tags.length == 2 &&
              a?.status == BookmarkStatus.archived
          ? all
          : null;
    }, reason: 'the guest changes never reached the guest store');
    expect(local[idFor(fav)]!.tags, ['later', 'reading']);
    expect(await h.rest.countAllBookmarks(), 0);

    await h.signInViaUi(tester, user);
    await waitFor(tester, find.text('Added 2 saved links to your account'));
    final docs = await eventually(tester, () async {
      final d = await h.rest.bookmarksOf(user.uid);
      return d.length == 2 ? d : null;
    }, reason: 'guest links never reached the account');
    final favDoc = docs[idFor(fav)]!;
    expect(favDoc['isFavorite'], isTrue);
    expect(favDoc['tags'], ['later', 'reading']);
    expect(favDoc['status'], 'unread');
    final archDoc = docs[idFor(arch)]!;
    expect(archDoc['status'], 'archived');
    expect(archDoc.containsKey('isFavorite'), isFalse);
    expect(archDoc.containsKey('tags'), isFalse);
    for (final id in [idFor(fav), idFor(arch)]) {
      expect(
        (docs[id]!['createdAt']! as TimestampString).dateTime,
        local[id]!.createdAt.toUtc(),
      );
    }
    expect(await h.localBookmarks(), isEmpty);

    // The account's list shows them where they belong.
    await waitFor(tester, find.text('Guest Favourite'));
    expect(find.text('Guest Archived'), findsNothing);
    await selectTab(tester, 'Favorites');
    await waitFor(tester, inCard('Guest Favourite', 'Unfavorite'));
    await selectTab(tester, 'Archive');
    await waitFor(tester, find.text('Guest Archived'));
    expect(find.text('Guest Favourite'), findsNothing);
  });

  testWidgets('s swipe-delete then Undo restores the favourite and tags', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('undo-meta');
    const url = 'https://e2e-undo-meta.example.org/keep';
    h.web.pages[url] = CannedPage(title: 'Keep My Stars');
    final id = idFor(url);

    await h.signInViaUi(tester, user);
    await h.addAndWait(tester, url, 'Keep My Stars');
    await tapInCard(tester, 'Keep My Stars', 'Favorite');
    await waitFor(tester, inCard('Keep My Stars', 'Unfavorite'));
    await h.editTags(tester, 'Keep My Stars', ['keep', 'later']);
    final original = await serverDoc(
      tester,
      user.uid,
      id,
      (d) => d['isFavorite'] == true && d['tags'] is List,
      reason: 'favourite and tags never reached Firestore',
    );
    expect(original['tags'], ['keep', 'later']);

    await tester.drag(
      find.ancestor(
        of: find.text('Keep My Stars'),
        matching: find.byType(Dismissible),
      ),
      const Offset(-600, 0),
    );
    await waitFor(tester, find.text('Removed'));
    await waitForAbsent(tester, find.text('Keep My Stars'));
    await eventually(
      tester,
      () async => await h.rest.bookmark(user.uid, id) == null ? true : null,
      reason: 'document was not deleted in the emulator',
    );

    await tapWhenReady(tester, find.text('Undo'));
    await waitFor(tester, find.text('Keep My Stars'));
    final restored = await eventually(
      tester,
      () => h.rest.bookmark(user.uid, id),
      reason: 'document was not restored in the emulator',
    );
    expect(restored['isFavorite'], isTrue);
    expect(restored['tags'], ['keep', 'later']);
    expect(restored['status'], 'unread');
    expect(restored['createdAt'], original['createdAt']);
    expect(restored['title'], 'Keep My Stars');
    expect(inCard('Keep My Stars', 'Unfavorite'), findsOneWidget);
    expect(find.text('#keep'), findsOneWidget);
    expect(find.text('#later'), findsOneWidget);
    await selectTab(tester, 'Favorites');
    await waitFor(tester, find.text('Keep My Stars'));
  });

  testWidgets('t the sort toggle reverses the order', (tester) async {
    await start(tester);
    final user = await h.createUser('sort');
    const older = 'https://e2e-sort.example.org/older';
    const newer = 'https://e2e-sort.example.org/newer';
    h.web.pages[older] = CannedPage(title: 'Older Link');
    h.web.pages[newer] = CannedPage(title: 'Newer Link');
    final toggle = find.byKey(const ValueKey('sort-toggle'));
    bool newerFirst() =>
        cardTop(tester, 'Newer Link') < cardTop(tester, 'Older Link');

    await h.signInViaUi(tester, user);
    await h.addAndWait(tester, older, 'Older Link');
    await pumpFor(tester, const Duration(milliseconds: 1500));
    await h.addAndWait(tester, newer, 'Newer Link');
    final docs = await h.rest.bookmarksOf(user.uid);
    expect(
      (docs[idFor(older)]!['createdAt']! as TimestampString).dateTime.isBefore(
        (docs[idFor(newer)]!['createdAt']! as TimestampString).dateTime,
      ),
      isTrue,
    );
    expect(
      find.descendant(of: toggle, matching: find.text('Newest first')),
      findsOneWidget,
    );
    expect(newerFirst(), isTrue);

    await tapWhenReady(tester, toggle);
    await waitFor(
      tester,
      find.descendant(of: toggle, matching: find.text('Oldest first')),
    );
    await tester.pump();
    expect(newerFirst(), isFalse);

    await tapWhenReady(tester, toggle);
    await waitFor(
      tester,
      find.descendant(of: toggle, matching: find.text('Newest first')),
    );
    await tester.pump();
    expect(newerFirst(), isTrue);
  });

  testWidgets('u re-saving a synced link with tracking params keeps its '
      'favourite and tags', (tester) async {
    await start(tester);
    final user = await h.createUser('dedupe-meta');
    const first = 'https://e2e-keep.example.org/post?id=9';
    const again =
        'https://E2E-KEEP.example.org/post/?utm_source=newsletter&id=9'
        '&utm_medium=email#comments';
    const normalized = 'https://e2e-keep.example.org/post?id=9';
    h.web.pages[normalized] = CannedPage(title: 'Keep Me Starred');
    final id = idFor(normalized);

    await h.signInViaUi(tester, user);
    await h.addAndWait(tester, first, 'Keep Me Starred');
    await tapInCard(tester, 'Keep Me Starred', 'Favorite');
    await h.editTags(tester, 'Keep Me Starred', ['saved', 'later']);
    final original = await serverDoc(
      tester,
      user.uid,
      id,
      (d) => d['isFavorite'] == true && d['tags'] is List,
      reason: 'favourite and tags never reached Firestore',
    );

    // Timestamps have microsecond precision; let a re-save show.
    await pumpFor(tester, const Duration(milliseconds: 1500));
    await h.addViaUi(tester, again);
    await waitForAddSheetClosed(tester);
    final after = await serverDoc(
      tester,
      user.uid,
      id,
      (d) => (d['updatedAt']! as TimestampString).dateTime.isAfter(
        (original['updatedAt']! as TimestampString).dateTime,
      ),
      reason: 'the re-save never reached Firestore',
    );
    expect((await h.rest.bookmarksOf(user.uid)).keys, [id]);
    expect(after['isFavorite'], isTrue);
    expect(after['tags'], ['saved', 'later']);
    expect(after['status'], 'unread');
    expect(after['createdAt'], original['createdAt']);
    expect(after['url'], first);
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.text('Keep Me Starred'), findsOneWidget);
    expect(inCard('Keep Me Starred', 'Unfavorite'), findsOneWidget);
    expect(find.text('#saved'), findsOneWidget);
    expect(find.text('#later'), findsOneWidget);
  });
}
