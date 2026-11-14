import 'dart:async';

import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/di/guest_migrator.dart';
import 'package:bookmark_app/di/session_host.dart';
import 'package:bookmark_app/share/share_coordinator.dart';
import 'package:bookmark_app/share/share_router.dart';
import 'package:features_auth/features_auth.dart' show authRepositoryProvider;
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// App theme: Material 3 from one seed colour.
abstract final class AppTheme {
  static const _seed = Color(0xFF3F51B5);

  /// Light theme.
  static ThemeData light() => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(seedColor: _seed),
  );

  /// Dark theme.
  static ThemeData dark() => ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: _seed,
      brightness: Brightness.dark,
    ),
  );
}

/// The root widget. Everything external comes in through [deps].
///
/// There is no sign-in gate (design 6.10): after session restore the list
/// opens in guest mode or in the signed-in account.
class BookmarkApp extends StatefulWidget {
  /// Creates the app.
  const BookmarkApp({required this.deps, super.key});

  /// Wired implementations (real from `bootstrap`, fakes in tests).
  final AppDependencies deps;

  @override
  State<BookmarkApp> createState() => _BookmarkAppState();
}

class _BookmarkAppState extends State<BookmarkApp> with WidgetsBindingObserver {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  late final SessionState _session;
  late final ShareCoordinator _coordinator;
  late final GuestMigrator _migrator;
  ShareRouter? _shareRouter;

  @override
  void initState() {
    super.initState();
    final deps = widget.deps;
    _session = SessionState(
      deps.authRepository,
      onSignedOut: () => unawaited(_explainGuestLeftovers()),
    );
    _coordinator = ShareCoordinator(
      queue: deps.pendingQueue,
      onEvent: _showEvent,
    );
    _migrator = GuestMigrator(
      local: deps.localBookmarkRepository,
      auth: deps.authRepository,
      onMigrated: (count) => _showMessage(
        count == 1
            ? 'Added 1 saved link to your account'
            : 'Added $count saved links to your account',
      ),
    );
    WidgetsBinding.instance.addObserver(this);
    final intake = deps.shareIntake;
    if (intake != null) {
      final router = ShareRouter(intake: intake, onUrl: _coordinator.onShare);
      _shareRouter = router;
      unawaited(router.start());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_coordinator.flushPending());
    }
  }

  /// After any sign-out the guest list is the device's guest store. Links
  /// that never reached an account (a failed or refused upload) are still
  /// there: they stay the guest's own and upload into whichever account
  /// signs in next (design 6.10), so say so instead of letting them appear
  /// unexplained. The account's cache is not touched here; only a sign-out
  /// the user confirmed clears it (SignOutSafely).
  Future<void> _explainGuestLeftovers() async {
    final local = widget.deps.localBookmarkRepository;
    var count = 0;
    Object? cursor;
    do {
      final page = (await local.fetchPage(cursor: cursor)).valueOrNull;
      if (page == null) return;
      count += page.items.length;
      cursor = page.nextCursor;
    } while (cursor != null);
    if (count == 0 || !mounted) return;
    _showMessage(
      count == 1
          ? "1 link on this device isn't in your account yet. It will be "
                'added to the next account you sign in with.'
          : "$count links on this device aren't in your account yet. They "
                'will be added to the next account you sign in with.',
    );
  }

  void _showEvent(ShareEvent event) {
    final message = switch (event) {
      ShareSaved() => 'Saved to Bookmarks',
      ShareQueued() => null,
      ShareDeferred() => "Couldn't save yet. It will be retried.",
      ShareFailed(:final failure) => failureMessage(failure),
      PendingFlushed(count: 1) => 'Saved 1 shared link',
      PendingFlushed(:final count) => 'Saved $count shared links',
    };
    if (message != null) _showMessage(message);
  }

  void _showMessage(String message) {
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_shareRouter?.dispose());
    _session.dispose();
    _coordinator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(widget.deps.authRepository),
      appDependenciesProvider.overrideWithValue(widget.deps),
      shareCoordinatorProvider.overrideWithValue(_coordinator),
      guestMigratorProvider.overrideWithValue(_migrator),
    ],
    child: MaterialApp(
      title: 'Bookmarks',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      scaffoldMessengerKey: _messengerKey,
      // The session scope wraps the navigator, so every route (sheets and
      // dialogs included) sees the current session's providers.
      builder: (_, navigator) =>
          SessionHost(session: _session, child: navigator!),
      home: const BookmarkListScreen(),
    ),
  );
}
