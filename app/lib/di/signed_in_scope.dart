import 'dart:async';

import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/share/share_coordinator.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:core/core.dart';
import 'package:features_auth/features_auth.dart';
import 'package:features_bookmarks/features_bookmarks.dart';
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

/// The signed-in uid, or null while signed out or unknown.
final sessionUidProvider = Provider<String?>(
  (ref) => ref.watch(
    authStateProvider.select(
      (state) => switch (state.value) {
        SignedIn(:final user) => user.uid,
        _ => null,
      },
    ),
  ),
);

/// Overrides for one signed-in session (design 6.3). The repository is
/// built lazily inside the scope, so it can only exist for a signed-in uid.
/// The feature providers declare `dependencies` on these seams, so Riverpod
/// builds them in this scope without being listed here.
List<Override> sessionOverrides(AppDependencies deps, String uid) => [
  currentUidProvider.overrideWithValue(uid),
  bookmarkRepositoryProvider.overrideWith(
    (ref) => deps.bookmarkRepositoryFactory(uid),
  ),
  metadataFetcherProvider.overrideWithValue(deps.metadataFetcher),
  pendingQueueProvider.overrideWithValue(deps.pendingQueue),
  signOutSafelyProvider.overrideWith(
    (ref) => SignOutSafely(
      auth: deps.authRepository,
      queue: deps.pendingQueue,
      repository: ref.watch(bookmarkRepositoryProvider),
    ),
  ),
  // Web saves skip the metadata fetch and stay `pending` (design 6.4).
  saveBookmarkProvider.overrideWith(
    (ref) => SaveBookmark(
      repository: ref.watch(bookmarkRepositoryProvider),
      metadata: ref.watch(metadataFetcherProvider),
      fetchMetadata: deps.fetchMetadata,
    ),
  ),
];

/// Shows [child] inside a per-uid [ProviderScope] only while signed in.
///
/// Signing out disposes the scope (and with it the repository); signing in
/// as someone else builds a fresh one. While signed out [child] is not built.
///
/// Each instance serves exactly one session: once its uid goes away it shows
/// the splash for good. Its route page can outlive the session while the
/// router's exit transition runs, and if the user signs in again during that
/// window the router builds a new page for the new session. Re-building
/// [child] here as well would mount the ShellRoute's navigator (a GlobalKey)
/// twice.
class SignedInScope extends ConsumerStatefulWidget {
  /// Creates a [SignedInScope].
  const SignedInScope({required this.child, super.key});

  /// Content that needs the signed-in providers.
  final Widget child;

  @override
  ConsumerState<SignedInScope> createState() => _SignedInScopeState();
}

class _SignedInScopeState extends ConsumerState<SignedInScope> {
  String? _boundUid;
  bool _ended = false;

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(sessionUidProvider);
    if (_ended) return const SplashScreen();
    if (uid == null) {
      _ended = _boundUid != null;
      return const SplashScreen();
    }
    final bound = _boundUid ??= uid;
    if (bound != uid) {
      _ended = true;
      return const SplashScreen();
    }
    final deps = ref.watch(appDependenciesProvider);
    return ProviderScope(
      key: ValueKey('session-$uid'),
      overrides: sessionOverrides(deps, uid),
      child: _SessionBinder(
        uid: uid,
        child: EnrichmentRunner(
          enabled: deps.enrichmentEnabled,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Hands the session's [SaveBookmark] to the [ShareCoordinator] while
/// mounted, which also flushes queued shares for the new session.
class _SessionBinder extends ConsumerStatefulWidget {
  const _SessionBinder({required this.uid, required this.child});

  final String uid;
  final Widget child;

  @override
  ConsumerState<_SessionBinder> createState() => _SessionBinderState();
}

class _SessionBinderState extends ConsumerState<_SessionBinder> {
  late final ShareCoordinator _coordinator;

  @override
  void initState() {
    super.initState();
    _coordinator = ref.read(shareCoordinatorProvider);
    // After the frame: attaching notifies listeners (the sign-in banner),
    // which must not happen mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        _coordinator.attachSession(widget.uid, ref.read(saveBookmarkProvider)),
      );
    });
  }

  @override
  void dispose() {
    _coordinator.detachSession(widget.uid);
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
