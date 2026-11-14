import 'package:bookmark_app/app.dart';
import 'package:bookmark_app/config/app_config.dart';
import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/firebase_options.dart';
import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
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
  Harness._(this.rest, this.auth, this.queue);

  /// Clears the emulators and the local queue, signs out, and wires a fresh
  /// dependency set. Call [initFirebaseForEmulators] first.
  static Future<Harness> create() async {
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
    // Drop untagged leftovers from earlier tests (tagged ones belong to
    // accounts that no longer exist).
    for (final entry in await queue.entriesFor('nobody')) {
      await queue.remove(entry);
    }
    final harness = Harness._(
      rest,
      EmulatorAuthRepository(FirebaseAuth.instance),
      queue,
    );
    return harness;
  }

  /// Emulator REST client.
  final EmulatorRest rest;

  /// Test-only auth over the Auth emulator.
  final EmulatorAuthRepository auth;

  /// The real SharedPreferences-backed queue the app uses.
  final SharedPreferencesPendingQueue queue;

  /// Share sheet driven by the test.
  final FakeShareIntake shares = FakeShareIntake();

  /// Canned pages served to the real metadata fetcher.
  final FakeWeb web = FakeWeb();

  var _userCount = 0;

  /// Mirrors `bootstrap()` with three test seams: [auth], [shares] and the
  /// fake HTTP client under the real `HttpMetadataFetcher`.
  late final AppDependencies deps = AppDependencies.forPlatform(
    isWeb: false,
    authRepository: auth,
    pendingQueue: queue,
    nativeMetadataFetcher: () => HttpMetadataFetcher(web.client),
    bookmarkRepositoryFactory: (uid) =>
        FirestoreBookmarkRepository(FirebaseFirestore.instance, uid),
    shareIntake: () => shares,
    clearLocalCache: () =>
        FirestoreBootstrap.clearLocalCache(FirebaseFirestore.instance),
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

  /// Taps "Continue with Google", which signs in as [user] through the
  /// emulator, and waits for the bookmark list.
  Future<void> signInViaUi(WidgetTester tester, TestUser user) async {
    auth.nextSignIn = (email: user.email, password: user.password);
    await tapWhenReady(tester, find.text('Continue with Google'));
    // Hit-testable: the route transition into the list has finished.
    await waitFor(tester, find.text('Add').hitTestable());
    auth.nextSignIn = null;
  }

  /// Opens the overflow menu, taps "Sign out".
  Future<void> tapSignOut(WidgetTester tester) async {
    await tapWhenReady(tester, find.byTooltip('More options'));
    await tapWhenReady(tester, find.text('Sign out'));
  }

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
