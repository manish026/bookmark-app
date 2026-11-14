import 'dart:async';

import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/di/signed_in_scope.dart';
import 'package:bookmark_app/share/share_coordinator.dart';
import 'package:bookmark_app/share/share_router.dart';
import 'package:core/core.dart';
import 'package:features_auth/features_auth.dart'
    show SignInScreen, authRepositoryProvider;
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Route paths.
abstract final class AppRoutes {
  /// Session restore in progress.
  static const splash = '/splash';

  /// Signed out.
  static const signIn = '/sign-in';

  /// The bookmark list (signed in only).
  static const home = '/';
}

/// Where [state] sends a user currently at [location]; null to stay.
String? authRedirect(AuthState state, String location) {
  final forced = switch (state) {
    AuthUnknown() => AppRoutes.splash,
    SignedOut() => AppRoutes.signIn,
    SignedIn() => null,
  };
  if (forced != null) return location == forced ? null : forced;
  return location == AppRoutes.splash || location == AppRoutes.signIn
      ? AppRoutes.home
      : null;
}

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
  late final _AuthListenable _auth;
  late final ShareCoordinator _coordinator;
  late final GoRouter _router;
  ShareRouter? _shareRouter;

  @override
  void initState() {
    super.initState();
    final deps = widget.deps;
    _auth = _AuthListenable(deps.authRepository, onSignedOut: _clearLocalCache);
    _coordinator = ShareCoordinator(
      queue: deps.pendingQueue,
      onEvent: _showEvent,
    );
    _router = GoRouter(
      initialLocation: AppRoutes.splash,
      refreshListenable: _auth,
      redirect: (_, state) => authRedirect(_auth.state, state.matchedLocation),
      routes: [
        GoRoute(
          path: AppRoutes.splash,
          builder: (_, _) => const SplashScreen(),
        ),
        GoRoute(path: AppRoutes.signIn, builder: (_, _) => const _SignInPage()),
        ShellRoute(
          builder: (_, _, child) => SignedInScope(child: child),
          routes: [
            GoRoute(
              path: AppRoutes.home,
              builder: (_, _) => const BookmarkListScreen(),
            ),
          ],
        ),
      ],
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

  /// After sign-out the next user on this device must not see cached data
  /// (design 6.3). Best effort: sign-out already succeeded.
  void _clearLocalCache() {
    unawaited(widget.deps.clearLocalCache().catchError((Object _) {}));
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
    if (message == null) return;
    _messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_shareRouter?.dispose());
    _router.dispose();
    _auth.dispose();
    _coordinator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWithValue(widget.deps.authRepository),
      appDependenciesProvider.overrideWithValue(widget.deps),
      shareCoordinatorProvider.overrideWithValue(_coordinator),
    ],
    child: MaterialApp.router(
      title: 'Bookmarks',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      scaffoldMessengerKey: _messengerKey,
      routerConfig: _router,
    ),
  );
}

/// Sign-in screen, with a banner when a share is waiting for sign-in.
class _SignInPage extends ConsumerWidget {
  const _SignInPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final awaiting = ref.watch(shareCoordinatorProvider).awaitingSignIn;
    return ValueListenableBuilder<bool>(
      valueListenable: awaiting,
      builder: (context, show, _) {
        if (!show) return const SignInScreen();
        final scheme = Theme.of(context).colorScheme;
        return Column(
          children: [
            Material(
              color: scheme.secondaryContainer,
              child: SafeArea(
                bottom: false,
                child: Semantics(
                  liveRegion: true,
                  child: ListTile(
                    leading: Icon(
                      Icons.link,
                      color: scheme.onSecondaryContainer,
                    ),
                    title: Text(
                      'Sign in to save your link',
                      style: TextStyle(color: scheme.onSecondaryContainer),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: const SignInScreen(),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Auth state as a [Listenable] for go_router; notifies only on real
/// changes (state kind or uid).
class _AuthListenable extends ChangeNotifier {
  _AuthListenable(AuthRepository repository, {required this.onSignedOut})
    : state = repository.currentState {
    _subscription = repository.watchAuthState().listen(_update);
  }

  /// Called on a SignedIn -> SignedOut transition.
  final void Function() onSignedOut;

  late final StreamSubscription<AuthState> _subscription;
  AuthState state;

  void _update(AuthState next) {
    final same = switch ((state, next)) {
      (SignedIn(user: final a), SignedIn(user: final b)) => a.uid == b.uid,
      (final AuthState a, final AuthState b) => a.runtimeType == b.runtimeType,
    };
    final signedOut = state is SignedIn && next is SignedOut;
    state = next;
    if (!same) notifyListeners();
    if (signedOut) onSignedOut();
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
