// End-to-end tests: the real app composition (BookmarkApp, real
// FirestoreBookmarkRepository, real HttpMetadataFetcher over a fake HTTP
// client, real SharedPreferences queue) against the Firebase Auth and
// Firestore emulators. Run with tool/e2e.sh.

import 'dart:async';
import 'dart:convert';

import 'package:bookmarks_data/bookmarks_data.dart';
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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Harness h;

  setUpAll(initFirebaseForEmulators);

  Future<void> start(WidgetTester tester) async {
    h = await Harness.create();
    addTearDown(() => h.dispose(tester));
    await h.pumpApp(tester);
  }

  testWidgets('1 sign-in gate: nothing reaches Firestore before login', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('gate');

    await waitFor(tester, find.text('Continue with Google').hitTestable());
    expect(find.text('Bookmarks'), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);

    // Give the app time to do anything it might do on its own.
    await pumpFor(tester, const Duration(seconds: 3));
    expect(await h.rest.countAllBookmarks(), 0);
    expect(find.text('Continue with Google'), findsOneWidget);

    await h.signInViaUi(tester, user);
    await waitFor(
      tester,
      find.text('Nothing saved yet — share a link from any app or tap Add'),
    );
    await pumpFor(tester, const Duration(seconds: 2));
    expect(await h.rest.countAllBookmarks(), 0);
  });

  testWidgets('2 Add button: document written, then metadata arrives', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('add');
    const raw = 'https://E2E-Add.example.org/articles/42/?utm_source=x#top';
    const normalized = 'https://e2e-add.example.org/articles/42';
    final page = CannedPage(
      title: 'The Answer Article',
      description: 'Everything about 42',
      siteName: 'E2E Times',
    )..gate = Completer<void>();
    h.web.pages[normalized] = page;

    await h.signInViaUi(tester, user);
    await h.addViaUi(tester, raw);

    final id = idFor(normalized);
    final doc = await eventually(
      tester,
      () => h.rest.bookmark(user.uid, id),
      reason: 'document users/${user.uid}/bookmarks/$id never appeared',
    );
    expect(doc['url'], raw);
    expect(doc['normalizedUrl'], normalized);
    expect(doc['source'], 'web');
    expect(doc['metadataStatus'], 'pending');
    expect(doc['metadataAttempts'], 0);
    expect(doc['status'], 'unread');
    expect(doc['savedFrom'], 'add');
    expect(doc['schemaVersion'], 1);
    expect(doc['createdAt'], isA<TimestampString>());
    expect(doc['updatedAt'], isA<TimestampString>());
    expect(doc.containsKey('title'), isFalse);
    expect((await h.rest.bookmarksOf(user.uid)).keys, [id]);

    // In the list before metadata: host as title, "fetching details".
    await waitFor(tester, find.text('e2e-add.example.org'));
    expect(find.text('fetching details…'), findsOneWidget);

    page.gate!.complete();
    await waitFor(tester, find.text('The Answer Article'));
    await waitForAbsent(tester, find.text('Add link'));
    expect(find.text('Everything about 42'), findsOneWidget);
    expect(find.text('E2E Times'), findsOneWidget);
    expect(find.text('fetching details…'), findsNothing);

    final enriched = (await h.rest.bookmark(user.uid, id))!;
    expect(enriched['title'], 'The Answer Article');
    expect(enriched['description'], 'Everything about 42');
    expect(enriched['siteName'], 'E2E Times');
    expect(enriched['metadataStatus'], 'complete');
    expect(enriched['metadataAttempts'], 1);
    expect(enriched['createdAt'], doc['createdAt']);
    expect(h.web.requests.map((u) => '$u'), contains(normalized));
  });

  testWidgets('3 share while signed in is saved immediately', (tester) async {
    await start(tester);
    final user = await h.createUser('share-in');
    const raw = 'https://e2e-share.example.org/story?id=3&fbclid=abc';
    const normalized = 'https://e2e-share.example.org/story?id=3';
    h.web.pages[normalized] = CannedPage(
      title: 'Shared While Signed In',
      description: 'desc',
    );

    await h.signInViaUi(tester, user);
    h.shares.push(raw);

    await waitFor(tester, find.text('Saved to Bookmarks'));
    final doc = (await h.rest.bookmark(user.uid, idFor(normalized)))!;
    expect(doc['url'], raw);
    expect(doc['savedFrom'], 'share');
    await waitFor(tester, find.text('Shared While Signed In'));
    expect(await h.queue.countFor(user.uid), 0);
  });

  testWidgets('4 share while signed out is queued, then saved exactly once', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('share-out');
    const raw = 'https://e2e-queued.example.org/later?utm_campaign=z';
    const normalized = 'https://e2e-queued.example.org/later';
    h.web.pages[normalized] = CannedPage(
      title: 'Queued Until Sign In',
      description: 'desc',
    );

    await waitFor(tester, find.text('Continue with Google').hitTestable());
    h.shares.push(raw);
    await waitFor(tester, find.text('Sign in to save your link'));
    expect(await h.queue.countFor(user.uid), 1);
    expect(await h.rest.countAllBookmarks(), 0);

    await h.signInViaUi(tester, user);
    await waitFor(tester, find.text('Queued Until Sign In'));
    await pumpFor(tester, const Duration(seconds: 3));

    expect(find.text('Queued Until Sign In'), findsOneWidget);
    final docs = await h.rest.bookmarksOf(user.uid);
    expect(docs.keys, [idFor(normalized)]);
    expect(docs.values.single['savedFrom'], 'share');
    expect(await h.rest.countAllBookmarks(), 1);
    expect(await h.queue.countFor(user.uid), 0);
  });

  testWidgets('5 duplicate save with tracking params keeps one document', (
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

  testWidgets('6 swipe to delete, then undo restores', (tester) async {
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

  testWidgets('7 second device: extension REST write appears live, enriched', (
    tester,
  ) async {
    await start(tester);
    final user = await h.createUser('device2');
    h.web.pages['https://example.com/articles/1?a=1&b=2'] = CannedPage(
      title: 'Golden Article',
      description: 'Written by the share extension',
    );

    await h.signInViaUi(tester, user);
    await waitFor(
      tester,
      find.text('Nothing saved yet — share a link from any app or tap Add'),
    );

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

  testWidgets(
    '8 unsynced item: confirm sign-out, never uploaded to another account, '
    'flushed for its owner',
    (tester) async {
      await start(tester);
      final alice = await h.createUser('alice');
      final bob = await h.createUser('bob');
      const url = 'https://e2e-unsynced.example.org/offline-save';
      h.web.pages[url] = CannedPage(title: 'Saved Offline', description: 'd');

      await h.signInViaUi(tester, alice);
      await waitFor(
        tester,
        find.text('Nothing saved yet — share a link from any app or tap Add'),
      );
      await pumpFor(tester, const Duration(seconds: 1));

      // The iOS share extension could not reach Firestore and left the link
      // in the App Group inbox, tagged with Alice's uid (design 6.4). The
      // native side of that channel is simulated; it drains exactly once.
      var inbox = <Map<String, Object?>>[
        {
          'url': url,
          'queuedAt': DateTime.now().millisecondsSinceEpoch,
          'uid': alice.uid,
        },
      ];
      const channel = MethodChannel(
        SharedPreferencesPendingQueue.inboxChannelName,
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'drain') return null;
        final drained = inbox;
        inbox = [];
        return drained;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      await h.tapSignOut(tester);
      await waitFor(tester, find.text('Unsynced links'));
      expect(
        find.textContaining("1 saved link hasn't synced yet"),
        findsOneWidget,
      );
      await tapWhenReady(tester, find.text('Sign out anyway'));
      await waitFor(tester, find.text('Continue with Google').hitTestable());
      expect(await h.queue.countFor(alice.uid), 1);
      expect(await h.rest.countAllBookmarks(), 0);

      // Bob signs in on the same device: Alice's link must not reach him.
      await h.signInViaUi(tester, bob);
      await waitFor(
        tester,
        find.text('Nothing saved yet — share a link from any app or tap Add'),
      );
      await pumpFor(tester, const Duration(seconds: 3));
      expect(find.text('Saved Offline'), findsNothing);
      expect(await h.rest.bookmarksOf(bob.uid), isEmpty);
      expect(await h.rest.countAllBookmarks(), 0);
      expect(await h.queue.countFor(alice.uid), 1);

      await h.tapSignOut(tester);
      await waitFor(tester, find.text('Continue with Google').hitTestable());
      expect(find.text('Unsynced links'), findsNothing);

      // Alice signs back in: her link is flushed into her account.
      await h.signInViaUi(tester, alice);
      await waitFor(tester, find.text('Saved Offline'));
      final docs = await h.rest.bookmarksOf(alice.uid);
      expect(docs.keys, [idFor(url)]);
      expect(docs.values.single['savedFrom'], 'share');
      expect(await h.rest.bookmarksOf(bob.uid), isEmpty);
      expect(await h.queue.countFor(alice.uid), 0);
    },
  );

  testWidgets('9 security: user A cannot read user B over REST', (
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
    await waitFor(tester, find.text('Continue with Google').hitTestable());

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

  testWidgets('10 sign out, then sign in again in the same app session', (
    tester,
  ) async {
    // Minimal reproduction of the sign-out -> sign-in path flows 8 and 9
    // depend on: the list must be usable again after re-signing in.
    await start(tester);
    final user = await h.createUser('again');

    await h.signInViaUi(tester, user);
    await h.tapSignOut(tester);
    await waitFor(tester, find.text('Continue with Google').hitTestable());
    expect(find.text('Unsynced links'), findsNothing);

    await h.signInViaUi(tester, user);
    expect(find.text('Bookmarks'), findsOneWidget);
  });
}
