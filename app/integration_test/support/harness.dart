import 'package:bookmark_app/app.dart';
import 'package:bookmark_app/config/app_config.dart';
import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/firebase_options.dart';
import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:core/core.dart';
import 'package:features_auth/features_auth.dart' show SignInSheet;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:metadata/metadata.dart';

import 'emulator_auth_repository.dart';
import 'emulator_rest.dart';
import 'fakes.dart';

const _config = AppConfig.fromEnvironment();

bool _firebaseReady = false;

/// Initialises Firebase once per test process exactly like `bootstrap()`:
/// Firebase, then the Auth emulator, then `FirestoreBootstrap.configure`.
/// Refuses to run against anything but the emulators of a `demo-*` project.
Future<void> initFirebaseForEmulators() async {
  if (_firebaseReady) return;
  final options = AppFirebaseOptions.current;
  if (!_config.useEmulator || !options.projectId.startsWith('demo-')) {
    throw StateError(
      'E2E tests only run against the emulators of a demo-* project. '
      'Run tool/e2e.sh (USE_EMULATOR=true).',
    );
  }
  await Firebase.initializeApp(options: options);
  await FirebaseAuth.instance.useAuthEmulator(
    _config.emulatorHost,
    _config.authEmulatorPort,
  );
  FirestoreBootstrap.configure(
    FirebaseFirestore.instance,
    emulatorHost: _config.emulatorHost,
    emulatorPort: _config.firestoreEmulatorPort,
  );
  _firebaseReady = true;
}

/// A test account in the Auth emulator.
typedef TestUser = ({String email, String password, String uid});

/// One test's world: the real app composition over the emulators, with the
/// test-only auth, share intake and fake internet.
class Harness {
  Harness._(this.rest, this.auth, this.queue, this.local, this.prompts);

  /// Clears the emulators and every piece of device state the app keeps
  /// (guest store, prompt counters, untagged and guest-tagged queue
  /// entries, unsynced-account marks, refused guest links), signs out, and
  /// wires a fresh dependency set. The soft sign-in
  /// prompt starts fresh when [prompt] is true, otherwise it is turned off
  /// ("don't ask again") so it cannot cover the list. Call
  /// [initFirebaseForEmulators] first.
  static Future<Harness> create({bool prompt = false}) async {
    final rest = EmulatorRest(
      host: _config.emulatorHost,
      projectId: AppFirebaseOptions.current.projectId,
      authPort: _config.authEmulatorPort,
      firestorePort: _config.firestoreEmulatorPort,
      apiKey: AppFirebaseOptions.current.apiKey,
    );
    await FirebaseAuth.instance.signOut();
    await rest.clearAll();
    final queue = SharedPreferencesPendingQueue();
    // Drop untagged and guest-tagged leftovers from earlier tests (entries
    // tagged to a real uid belong to accounts that no longer exist).
    for (final entry in await queue.entriesFor(guestUid)) {
      await queue.remove(entry);
    }
    final local = LocalBookmarkRepository();
    final existing = await local.fetchPage(limit: 1000);
    for (final bookmark in existing.valueOrNull?.items ?? const <Bookmark>[]) {
      await local.delete(bookmark.id);
    }
    // A mark left by an earlier test would keep every later sign-out from
    // clearing the cache. (Unconfirmed deletes are per uid, and every test
    // uses fresh accounts.)
    final marks = SharedPreferencesUnsyncedAccountsStore();
    for (final uid in await marks.load()) {
      await marks.remove(uid);
    }
    await SharedPreferencesSkippedGuestLinksStore().save({});
    final prompts = SharedPreferencesPromptStateStore();
    await prompts.save(SignInPromptState(dismissedForever: !prompt));
    return Harness._(
      rest,
      EmulatorAuthRepository(FirebaseAuth.instance),
      queue,
      local,
      prompts,
    );
  }

  /// Emulator REST client.
  final EmulatorRest rest;

  /// Test-only auth over the Auth emulator.
  final EmulatorAuthRepository auth;

  /// The real SharedPreferences-backed queue the app uses.
  final SharedPreferencesPendingQueue queue;

  /// The real guest store the app uses (emptied by [create]).
  final LocalBookmarkRepository local;

  /// The real prompt-state store the app uses.
  final SharedPreferencesPromptStateStore prompts;

  /// Every uid the Firestore repository factory was called for.
  final List<String> factoryCalls = [];

  /// Cache clears that finished.
  int cacheClears = 0;

  /// The real device stores the app uses.
  final unsyncedAccounts = SharedPreferencesUnsyncedAccountsStore();
  final pendingDeletes = SharedPreferencesPendingDeletesStore();

  /// Share sheet driven by the test.
  final FakeShareIntake shares = FakeShareIntake();

  /// Canned pages served to the real metadata fetcher.
  final FakeWeb web = FakeWeb();

  var _userCount = 0;

  /// Mirrors `bootstrap()` with three test seams: [auth], [shares] and the
  /// fake HTTP client under the real `HttpMetadataFetcher`. The Firestore
  /// factory is the real one, recorded in [factoryCalls].
  late final AppDependencies deps = AppDependencies.forPlatform(
    isWeb: false,
    authRepository: auth,
    pendingQueue: queue,
    // The fake web uses made-up hostnames, so DNS must not be consulted: the
    // resolver reports a public address and the fake client answers.
    nativeMetadataFetcher: () => HttpMetadataFetcher(
      web.client,
      resolver: (_) async => const ['93.184.216.34'],
    ),
    bookmarkRepositoryFactory: (uid) {
      factoryCalls.add(uid);
      return FirestoreBookmarkRepository(
        FirebaseFirestore.instance,
        uid,
        pendingDeletes: pendingDeletes,
      );
    },
    shareIntake: () => shares,
    localBookmarkRepository: local,
    promptStateStore: prompts,
    unsyncedAccountsStore: unsyncedAccounts,
    skippedGuestLinksStore: SharedPreferencesSkippedGuestLinksStore(),
    clearLocalCache: () async {
      await FirestoreBootstrap.clearLocalCache(FirebaseFirestore.instance);
      cacheClears++;
    },
  );

  /// Creates a unique emulator account named after [label].
  Future<TestUser> createUser(String label) async {
    final email =
        '$label-${_userCount++}-${DateTime.now().microsecondsSinceEpoch}'
        '@e2e.test';
    const password = 'e2e-password';
    final created = await rest.signUp(email, password);
    return (email: email, password: password, uid: created.uid);
  }

  /// Boots `BookmarkApp` with [deps].
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(BookmarkApp(deps: deps));
    await tester.pump();
  }

  /// Signs in as [user] from the overflow menu ("Sync across devices").
  Future<void> signInViaUi(WidgetTester tester, TestUser user) async {
    await tapWhenReady(tester, find.byTooltip('More options'));
    await tapWhenReady(tester, find.text('Sync across devices'));
    await signInFromSheet(tester, user);
  }

  /// Taps "Continue with Google" on the open sign-in sheet, which signs in
  /// as [user] through the emulator, and waits for the account's list.
  Future<void> signInFromSheet(WidgetTester tester, TestUser user) async {
    auth.nextSignIn = (email: user.email, password: user.password);
    await tapWhenReady(
      tester,
      find.descendant(
        of: find.byType(SignInSheet),
        matching: find.text('Continue with Google'),
      ),
    );
    await pumpUntil(
      tester,
      () => switch (auth.currentState) {
        SignedIn(user: final u) => u.uid == user.uid,
        _ => false,
      },
      reason: 'never signed in as ${user.email}',
    );
    auth.nextSignIn = null;
    await waitForAbsent(tester, find.byType(SignInSheet));
    // The account scope is up once it built the Firestore repository.
    await pumpUntil(
      tester,
      () => factoryCalls.isNotEmpty && factoryCalls.last == user.uid,
      reason: 'the account scope for ${user.email} never started',
    );
    await waitFor(tester, find.text('Add').hitTestable());
  }

  /// Opens the overflow menu, taps "Sign out".
  Future<void> tapSignOut(WidgetTester tester) async {
    await tapWhenReady(tester, find.byTooltip('More options'));
    await tapWhenReady(tester, find.text('Sign out'));
  }

  /// Waits until the app is back in guest mode with a usable list.
  Future<void> waitForGuest(WidgetTester tester) async {
    await pumpUntil(
      tester,
      () => auth.currentState is SignedOut,
      reason: 'never signed out',
    );
    await pumpFor(tester, const Duration(milliseconds: 300));
    await waitFor(tester, find.text('Add').hitTestable());
  }

  /// Everything in the guest store, newest first.
  Future<List<Bookmark>> localBookmarks() async =>
      (await local.fetchPage(limit: 1000)).valueOrNull?.items ?? const [];

  /// Saves [url] through the Add sheet. Does not wait for the sheet to close.
  Future<void> addViaUi(WidgetTester tester, String url) async {
    await tapWhenReady(tester, find.text('Add'));
    await waitFor(tester, find.byType(TextField).hitTestable());
    await tester.enterText(find.byType(TextField), url);
    await tester.pump();
    await tapWhenReady(tester, find.text('Save'));
  }

  /// Tears down the app and test seams.
  Future<void> dispose(WidgetTester tester) async {
    // Unmount the app first so nothing listens while auth goes away.
    await tester.pumpWidget(const SizedBox.shrink());
    await FirebaseAuth.instance.signOut();
    await auth.dispose();
    await shares.close();
    rest.close();
  }
}

/// Default patience for anything that crosses the emulator.
const defaultWait = Duration(seconds: 30);

/// Pumps real frames until [finder] matches at least one widget.
Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = defaultWait,
}) => pumpUntil(
  tester,
  () => finder.evaluate().isNotEmpty,
  timeout: timeout,
  reason: 'Timed out waiting for $finder',
);

/// Waits until [finder] can receive a tap (not covered, not mid-transition),
/// then taps it.
Future<void> tapWhenReady(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = defaultWait,
}) async {
  await waitFor(tester, finder.hitTestable(), timeout: timeout);
  await tester.tap(finder.hitTestable().first);
  await tester.pump();
}

/// Pumps real frames until [finder] matches nothing.
Future<void> waitForAbsent(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = defaultWait,
}) => pumpUntil(
  tester,
  () => finder.evaluate().isEmpty,
  timeout: timeout,
  reason: 'Timed out waiting for $finder to disappear',
);

/// Pumps real frames until [condition] holds or [timeout] passes.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = defaultWait,
  String reason = 'Timed out',
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail(reason);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pump();
  }
}

/// Polls the async [probe] (e.g. an emulator REST read), pumping frames in
/// between, until it returns a non-null value; returns that value.
Future<T> eventually<T extends Object>(
  WidgetTester tester,
  Future<T?> Function() probe, {
  Duration timeout = defaultWait,
  String reason = 'Timed out',
}) async {
  final deadline = DateTime.now().add(timeout);
  while (true) {
    final value = await probe();
    if (value != null) return value;
    if (DateTime.now().isAfter(deadline)) fail(reason);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await tester.pump();
  }
}

/// Keeps pumping real frames for [duration] (lets background work run).
Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pump();
  }
}

/// Firestore document id for [normalizedUrl]: SHA-256 hex (design 6.2).
String idFor(String normalizedUrl) => bookmarkIdFor(normalizedUrl);
