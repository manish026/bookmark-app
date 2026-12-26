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
  /// signed-out transition, whatever caused it; [onUnconfirmedSignOut] only
  /// on those that did not go through [confirmedSignOutAuth].
  SessionState(
    AuthRepository repository, {
    this.onSignedOut,
    this.onUnconfirmedSignOut,
  }) : auth = repository.currentState {
    _subscription = repository.watchAuthState().listen(_update);
  }

  /// Called on a SignedIn -> SignedOut transition. It must not drop local
  /// data: a revoked token or an auth error also signs out, and only a
  /// sign-out the user confirmed through [SignOutSafely] clears the cache.
  final void Function()? onSignedOut;

  /// Called with the uid on a SignedIn -> SignedOut transition the user did
  /// not confirm (revoked token, auth error, anything but [SignOutSafely]).
  /// Firestore keeps that account's unsent writes in the cache, so the app
  /// marks it and no later sign-out may clear the cache until it is back
  /// (design 6.3).
  final void Function(String uid)? onUnconfirmedSignOut;

  /// Uid whose confirmed sign-out is in progress.
  String? _confirming;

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

  /// Runs [clear] with no session scope built: the splash shows, and one
  /// frame passes first so the outgoing account scope (enrichment, guest
  /// migration, list) is disposed before the clear starts. Anything that
  /// used Firestore between `terminate` and `clearPersistence` would restart
  /// it and make the clear fail.
  Future<void> clearLocalCache(Future<void> Function() clear) async {
    _clears++;
    notifyListeners();
    try {
      await SchedulerBinding.instance.endOfFrame;
      await clear();
    } finally {
      _clears--;
      notifyListeners();
    }
  }

  /// [auth] for the confirmed sign-out of [uid] ([SignOutSafely]): the
  /// sign-out it performs is not reported to [onUnconfirmedSignOut].
  AuthRepository confirmedSignOutAuth(AuthRepository auth, String uid) =>
      _ConfirmedSignOutAuth(auth, this, uid);

  void _update(AuthState next) {
    final same = switch ((auth, next)) {
      (SignedIn(user: final a), SignedIn(user: final b)) => a.uid == b.uid,
      (final AuthState a, final AuthState b) => a.runtimeType == b.runtimeType,
    };
    final previous = auth;
    final signedOutUid = previous is SignedIn && next is SignedOut
        ? previous.user.uid
        : null;
    auth = next;
    if (!same) {
      generation++;
      notifyListeners();
    }
    if (signedOutUid == null) return;
    if (_confirming == signedOutUid) {
      _confirming = null;
    } else {
      onUnconfirmedSignOut?.call(signedOutUid);
    }
    onSignedOut?.call();
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

/// Marks the sign-out it performs as confirmed in [SessionState].
class _ConfirmedSignOutAuth implements AuthRepository {
  _ConfirmedSignOutAuth(this._inner, this._session, this._uid);

  final AuthRepository _inner;
  final SessionState _session;
  final String _uid;

  @override
  AuthState get currentState => _inner.currentState;

  @override
  Stream<AuthState> watchAuthState() => _inner.watchAuthState();

  @override
  Future<Result<AuthUser>> signInWithGoogle() => _inner.signInWithGoogle();

  @override
  Future<Result<void>> signOut() async {
    // Set before the call: the auth stream may report the sign-out while
    // it is still running.
    _session._confirming = _uid;
    final result = await _inner.signOut();
    if (!result.isOk && _session._confirming == _uid) {
      _session._confirming = null;
    }
    return result;
  }
}

Future<void> _requestSignIn(BuildContext context) async {
  await showSignInSheet(context);
}

/// Seams shared by the guest and the signed-in scope.
List<Override> _commonOverrides(AppDependencies deps) => [
  metadataFetcherProvider.overrideWithValue(deps.metadataFetcher),
  lessonsProvider.overrideWithValue(deps.lessons),
  topicsProvider.overrideWithValue(deps.topics),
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
  accountLabelProvider.overrideWithValue(null),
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
/// The cache is cleared (through [session], which holds every scope back
/// meanwhile) only after a sign-out the user confirmed, whose unsent writes
/// were safely copied into the queue, and while no other account has unsent
/// writes in the cache. [accountLabel] (email or display name) is shown in
/// the avatar menu.
List<Override> accountOverrides(
  AppDependencies deps,
  String uid, {
  required SessionState session,
  String? accountLabel,
}) => [
  isSignedInProvider.overrideWithValue(true),
  accountLabelProvider.overrideWithValue(accountLabel),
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
      auth: session.confirmedSignOutAuth(deps.authRepository, uid),
      queue: deps.pendingQueue,
      repository: repository,
      unsynced: switch (repository) {
        final UnsyncedSaves u => u,
        _ => null,
      },
      flushPending: flush.call,
      unsyncedAccounts: deps.unsyncedAccountsStore,
      clearLocalCache: () => session.clearLocalCache(deps.clearLocalCache),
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
    final label = switch (session.auth) {
      SignedIn(:final user) => user.email ?? user.displayName,
      _ => null,
    };
    if (id == null || session.clearingCache) {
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
          : accountOverrides(deps, id, session: session, accountLabel: label),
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
/// and for an account also settles what an earlier session of it left on
/// the device ([SettleSignedInAccount]: unconfirmed deletes, the unsent
/// writes mark), migrates the guest store and adopts guest-tagged queue
/// leftovers.
///
/// When settling or the migration fails for a reason that can pass
/// (offline, unknown, session not ready) it is retried when the app resumes
/// and every [_retryInterval] while this account session lasts. Links the
/// backend refused are not retried (the [GuestMigrator] remembers them).
/// The [GuestMigrator] serialises runs and deletes a guest link only after
/// its upload was confirmed.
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
  bool _syncing = false;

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
    await _sync();
    if (!mounted) return;
    await _coordinator.adoptGuestEntries(id);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _isAccount) {
      unawaited(_sync());
    }
  }

  static bool _recoverable(Failure? failure) =>
      failure is Offline || failure is Unknown || failure is Unauthenticated;

  /// One settle-and-migrate run at a time from this session; schedules the
  /// next retry only after a failure that can pass.
  Future<void> _sync() async {
    if (_syncing || !mounted) return;
    _syncing = true;
    _retry?.cancel();
    final id = widget.sessionId;
    final repository = ref.read(bookmarkRepositoryProvider);
    final deps = ref.read(appDependenciesProvider);
    final migrator = ref.read(guestMigratorProvider);
    try {
      final settled = await SettleSignedInAccount(
        repository: repository,
        accounts: deps.unsyncedAccountsStore,
        unsynced: switch (repository) {
          final UnsyncedSaves u => u,
          _ => null,
        },
      )(id);
      if (!mounted) return;
      final migrated = await migrator.migrate(
        id,
        repository,
        isCurrent: () => mounted,
      );
      final retry =
          _recoverable(settled.failureOrNull) ||
          _recoverable(migrated?.failureOrNull);
      if (mounted && retry) _retry = Timer(_retryInterval, _sync);
    } finally {
      _syncing = false;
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
