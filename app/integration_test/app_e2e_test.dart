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

    // In the list before metadata: host as title, "fetching details".
    await waitFor(tester, find.text('e2e-guest.example.org'));
    expect(find.text('fetching details…'), findsOneWidget);
    final pending = (await h.localBookmarks()).single;
    expect(pending.url, raw);
    expect(pending.normalizedUrl, normalized);
    expect(pending.metadataStatus, MetadataStatus.pending);
    await pumpFor(tester, const Duration(seconds: 1));
    expect(find.text(_promptTitle), findsNothing);

    page.gate!.complete();
    await waitFor(tester, find.text('The Guest Article'));
    await waitFor(tester, find.text(_promptTitle));
    expect(find.text('Saved without an account'), findsOneWidget);
    final enriched = (await h.localBookmarks()).single;
    expect(enriched.title, 'The Guest Article');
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
    await waitForAbsent(tester, find.text('Add link'));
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
    await waitForAbsent(tester, find.text('Add link'));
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
    await waitForAbsent(tester, find.text('Add link'));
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
      await waitForAbsent(tester, find.text('Add link'));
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
      await waitForAbsent(tester, find.text('Add link'));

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
    await waitForAbsent(tester, find.text('Add link'));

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
}
