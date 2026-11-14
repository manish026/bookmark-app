import 'dart:async';

import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/di/guest_migrator.dart';
import 'package:bookmark_app/share/share_coordinator.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_auth/features_auth.dart' show showSignInSheet;
import 'package:features_bookmarks/features_bookmarks.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';

/// Overridden at the root with the app's [AppDependencies].
final appDependenciesProvider = Provider<AppDependencies>(
  (ref) => throw UnimplementedError('appDependenciesProvider not overridden'),
);

/// Overridden at the root with the app's [ShareCoordinator].
final shareCoordinatorProvider = Provider<ShareCoordinator>(
  (ref) => throw UnimplementedError('shareCoordinatorProvider not overridden'),
);

/// Overridden at the root with the app's single [GuestMigrator].
final guestMigratorProvider = Provider<GuestMigrator>(
  (ref) => throw UnimplementedError('guestMigratorProvider not overridden'),
);

/// The auth state the app shell follows, as a [Listenable].
///
/// Notifies only on real changes (state kind or uid) and around a local
/// cache clear. [generation] counts the auth changes, so signing out and
/// back in as the same user, even within one frame, still starts a new
/// session.
class SessionState extends ChangeNotifier {
  /// Follows [repository]. [onSignedOut] runs on every signed-in to
  /// signed-out transition, whatever caused it.
  SessionState(AuthRepository repository, {this.onSignedOut})
    : auth = repository.currentState {
    _subscription = repository.watchAuthState().listen(_update);
  }

  /// Called on a SignedIn -> SignedOut transition. It must not drop local
  /// data: a revoked token or an auth error also signs out, and only a
  /// sign-out the user confirmed through [SignOutSafely] clears the cache.
  final void Function()? onSignedOut;

  late final StreamSubscription<AuthState> _subscription;

  /// Latest auth state.
  AuthState auth;

  /// Number of session changes so far.
  int generation = 0;

  int _clears = 0;

  /// Whether the local cache is being cleared. No signed-in scope is built
  /// meanwhile, so a quick sign-in cannot start Firestore before
  /// `clearPersistence` ran (it would then fail and keep the old cache).
  bool get clearingCache => _clears > 0;

  /// Runs [clear] while holding back signed-in scopes.
  Future<void> clearLocalCache(Future<void> Function() clear) async {
    _clears++;
    notifyListeners();
    try {
      await clear();
    } finally {
      _clears--;
      notifyListeners();
    }
  }

  void _update(AuthState next) {
    final same = switch ((auth, next)) {
      (SignedIn(user: final a), SignedIn(user: final b)) => a.uid == b.uid,
      (final AuthState a, final AuthState b) => a.runtimeType == b.runtimeType,
    };
    final signedOut = auth is SignedIn && next is SignedOut;
    auth = next;
    if (!same) {
      generation++;
      notifyListeners();
    }
    if (signedOut) onSignedOut?.call();
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

Future<void> _requestSignIn(BuildContext context) async {
  await showSignInSheet(context);
}

/// Seams shared by the guest and the signed-in scope.
List<Override> _commonOverrides(AppDependencies deps) => [
  metadataFetcherProvider.overrideWithValue(deps.metadataFetcher),
  pendingQueueProvider.overrideWithValue(deps.pendingQueue),
  enrichmentEnabledProvider.overrideWithValue(deps.enrichmentEnabled),
  promptStateStoreProvider.overrideWithValue(deps.promptStateStore),
  requestSignInProvider.overrideWithValue(_requestSignIn),
  // Web saves skip the metadata fetch and stay `pending` (design 6.4).
  saveBookmarkProvider.overrideWith(
    (ref) => SaveBookmark(
      repository: ref.watch(bookmarkRepositoryProvider),
      metadata: ref.watch(metadataFetcherProvider),
      fetchMetadata: deps.fetchMetadata,
    ),
  ),
];

/// Overrides for guest mode (design 6.10): the device's local store, no
/// account, nothing that touches Firebase.
List<Override> guestOverrides(AppDependencies deps) => [
  isSignedInProvider.overrideWithValue(false),
  currentUidProvider.overrideWithValue(guestUid),
  bookmarkRepositoryProvider.overrideWithValue(deps.localBookmarkRepository),
  // Not offered to guests; harmless if read (nothing to flush).
  signOutSafelyProvider.overrideWith(
    (ref) => SignOutSafely(auth: deps.authRepository, queue: deps.pendingQueue),
  ),
  ..._commonOverrides(deps),
];

/// Overrides for one signed-in session (design 6.3). The repository is
/// built lazily inside the scope, so it only exists for a signed-in uid.
/// The feature providers declare `dependencies` on these seams, so Riverpod
/// builds them in this scope without being listed here.
///
/// [clearLocalCache] runs only after a sign-out the user confirmed and
/// whose unsent writes were safely copied into the queue.
List<Override> accountOverrides(
  AppDependencies deps,
  String uid, {
  required Future<void> Function() clearLocalCache,
}) => [
  isSignedInProvider.overrideWithValue(true),
  currentUidProvider.overrideWithValue(uid),
  bookmarkRepositoryProvider.overrideWith(
    (ref) => deps.bookmarkRepositoryFactory(uid),
  ),
  signOutSafelyProvider.overrideWith((ref) {
    final repository = ref.watch(bookmarkRepositoryProvider);
    // Saves queued shares before counting; no link-preview fetch, so
    // signing out never waits on it (enrichment fills metadata later).
    final flush = FlushPendingShares(
      queue: deps.pendingQueue,
      save: SaveBookmark(
        repository: repository,
        metadata: deps.metadataFetcher,
        fetchMetadata: false,
      ),
    );
    return SignOutSafely(
      auth: deps.authRepository,
      queue: deps.pendingQueue,
      repository: repository,
      unsynced: switch (repository) {
        final UnsyncedSaves u => u,
        _ => null,
      },
      flushPending: flush.call,
      clearLocalCache: clearLocalCache,
    );
  }),
  ..._commonOverrides(deps),
];

/// Puts [child] (the app's navigator) inside the scope of the current
/// session: the splash while auth is unknown, otherwise the guest scope or
/// the signed-in scope of the current uid.
///
/// Each scope serves exactly one session. When the session changes, one
/// frame shows the splash so the previous scope and everything inside it,
/// including the navigator and its GlobalKey, is gone before the next scope
/// builds a fresh one. Nothing is ever carried over between sessions.
class SessionHost extends ConsumerStatefulWidget {
  /// Creates a [SessionHost] following [session].
  const SessionHost({required this.session, required this.child, super.key});

  /// Auth state to follow.
  final SessionState session;

  /// Content that needs the session providers.
  final Widget child;

  @override
  ConsumerState<SessionHost> createState() => _SessionHostState();
}

class _SessionHostState extends ConsumerState<SessionHost> {
  /// Key of the scope built in the last frame; null if none was.
  String? _built;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_changed);
  }

  @override
  void didUpdateWidget(SessionHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      oldWidget.session.removeListener(_changed);
      widget.session.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final id = switch (session.auth) {
      AuthUnknown() => null,
      SignedOut() => guestUid,
      SignedIn(:final user) => user.uid,
    };
    if (id == null || (id != guestUid && session.clearingCache)) {
      _built = null;
      return const SplashScreen();
    }
    final key = '$id#${session.generation}';
    if (_built != null && _built != key) {
      _built = null;
      SchedulerBinding.instance.addPostFrameCallback((_) => _changed());
      return const SplashScreen();
    }
    _built = key;
    final deps = ref.watch(appDependenciesProvider);
    return ProviderScope(
      key: ValueKey('session-$key'),
      overrides: id == guestUid
          ? guestOverrides(deps)
          : accountOverrides(
              deps,
              id,
              clearLocalCache: () =>
                  session.clearLocalCache(deps.clearLocalCache),
            ),
      child: _SessionBinder(
        sessionId: id,
        child: EnrichmentRunner(
          enabled: deps.enrichmentEnabled,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Starts the session once mounted: hands its [SaveBookmark] to the
/// [ShareCoordinator] (which flushes queued shares and the native inbox),
/// and for an account also migrates the guest store and adopts guest-tagged
/// queue leftovers.
///
/// A migration that leaves guest links behind (failed or refused upload) is
/// retried when the app resumes and every [_retryInterval] while this
/// account session lasts. The [GuestMigrator] serialises runs and deletes a
/// guest link only after its upload was confirmed.
class _SessionBinder extends ConsumerStatefulWidget {
  const _SessionBinder({required this.sessionId, required this.child});

  /// [guestUid] or the signed-in uid.
  final String sessionId;
  final Widget child;

  @override
  ConsumerState<_SessionBinder> createState() => _SessionBinderState();
}

const _retryInterval = Duration(seconds: 60);

class _SessionBinderState extends ConsumerState<_SessionBinder>
    with WidgetsBindingObserver {
  late final ShareCoordinator _coordinator;
  Timer? _retry;
  bool _migrating = false;

  bool get _isAccount => widget.sessionId != guestUid;

  @override
  void initState() {
    super.initState();
    _coordinator = ref.read(shareCoordinatorProvider);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _start() async {
    final id = widget.sessionId;
    unawaited(_coordinator.attachSession(id, ref.read(saveBookmarkProvider)));
    if (!_isAccount) return;
    await _migrate();
    await _coordinator.adoptGuestEntries(id);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isAccount) {
      unawaited(_migrate());
    }
  }

  /// One migration run at a time from this session; schedules the next
  /// retry while guest links remain.
  Future<void> _migrate() async {
    if (_migrating || !mounted) return;
    _migrating = true;
    _retry?.cancel();
    final migrator = ref.read(guestMigratorProvider);
    try {
      await migrator.migrate(
        widget.sessionId,
        ref.read(bookmarkRepositoryProvider),
      );
      final left = await migrator.hasGuestBookmarks();
      if (mounted && left) _retry = Timer(_retryInterval, _migrate);
    } finally {
      _migrating = false;
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _coordinator.detachSession(widget.sessionId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Shown while the session is being restored.
class SplashScreen extends StatelessWidget {
  /// Creates a [SplashScreen].
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(
    key: ValueKey('splash'),
    body: Center(child: CircularProgressIndicator(semanticsLabel: 'Loading')),
  );
}
