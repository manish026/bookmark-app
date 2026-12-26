import 'dart:io' show Directory;

import 'package:auth/auth.dart';
import 'package:bookmark_app/app.dart';
import 'package:bookmark_app/config/app_config.dart';
import 'package:bookmark_app/dev/emulator_google_gateway.dart';
import 'package:bookmark_app/di/app_dependencies.dart';
import 'package:bookmark_app/digest/android_digest_platform.dart';
import 'package:bookmark_app/digest/digest_platform.dart';
import 'package:bookmark_app/firebase_options.dart';
import 'package:bookmark_app/lesson/file_lesson_store.dart';
import 'package:bookmark_app/lesson/file_topic_store.dart';
import 'package:bookmark_app/lesson/just_audio_lesson_player.dart';
import 'package:bookmark_app/share/share_intake.dart';
import 'package:bookmarks_data/bookmarks_data.dart';
import 'package:bookmarks_domain/bookmarks_domain.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:features_bookmarks/features_bookmarks.dart'
    show Lessons, Topics;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:metadata/metadata.dart';
import 'package:path_provider/path_provider.dart';

/// Initialises Firebase with [options]. Injectable so tests never touch
/// real Firebase.
typedef FirebaseInitializer = Future<void> Function(FirebaseOptions options);

/// Joins the shared iOS/macOS keychain access group. Injectable so tests can
/// simulate a wrong team id or missing entitlement.
typedef KeychainConfigurer = Future<void> Function(String group);

Future<void> _initializeFirebase(FirebaseOptions options) async {
  await Firebase.initializeApp(options: options);
}

/// The only place that wires concrete data/auth/metadata implementations to
/// the domain interfaces.
///
/// Order matters: Firebase first, then the shared keychain (before anything
/// else touches Auth), then the emulators, then Firestore settings.
Future<AppDependencies> bootstrap({
  AppConfig config = const AppConfig.fromEnvironment(),
  FirebaseInitializer initializeFirebase = _initializeFirebase,
  KeychainConfigurer configureKeychain = configureSharedKeychain,
}) async {
  await initializeFirebase(AppFirebaseOptions.current);

  final keychainGroup = config.keychainGroup;
  if (keychainGroup != null && keychainGroup.isNotEmpty) {
    try {
      await configureKeychain(keychainGroup);
    } on Object catch (error) {
      // A wrong team id or missing entitlement must not take guests down with
      // it: the app starts, just without the session shared with the share
      // extension.
      debugPrint(
        'Shared keychain "$keychainGroup" could not be configured '
        '($error); continuing without a shared session. Check the keychain '
        'access group entitlement and the team id.',
      );
    }
  }

  final firestore = FirebaseFirestore.instance;
  final pendingDeletes = SharedPreferencesPendingDeletesStore();
  if (config.useEmulator) {
    await FirebaseAuth.instance.useAuthEmulator(
      config.emulatorHost,
      config.authEmulatorPort,
    );
  }
  FirestoreBootstrap.configure(
    firestore,
    emulatorHost: config.useEmulator ? config.emulatorHost : null,
    emulatorPort: config.useEmulator ? config.firestoreEmulatorPort : null,
  );

  final learning = await _startLessons(config);
  return AppDependencies.forPlatform(
    isWeb: kIsWeb,
    authRepository: FirebaseAuthRepository(
      google: config.useEmulator
          ? EmulatorGoogleSignInGateway()
          : DefaultGoogleSignInGateway(
              clientId: config.googleClientId,
              serverClientId: config.googleServerClientId,
            ),
    ),
    pendingQueue: SharedPreferencesPendingQueue(),
    nativeMetadataFetcher: () => HttpMetadataFetcher(createSafeHttpClient()),
    lessons: learning?.lessons,
    topics: learning?.topics,
    digest: await _startDigest(config),
    digestWriter: digestWriterFor(config),
    digestTime: parseDigestTime(config.digestTime),
    bookmarkRepositoryFactory: (uid) => FirestoreBookmarkRepository(
      firestore,
      uid,
      pendingDeletes: pendingDeletes,
    ),
    shareIntake: PlatformShareIntake.new,
    // Guest mode (design 6.10): one device-local store for the app's
    // lifetime, on SharedPreferences (browser storage on web).
    localBookmarkRepository: LocalBookmarkRepository(),
    promptStateStore: SharedPreferencesPromptStateStore(),
    unsyncedAccountsStore: SharedPreferencesUnsyncedAccountsStore(),
    skippedGuestLinksStore: SharedPreferencesSkippedGuestLinksStore(),
    clearLocalCache: () => FirestoreBootstrap.clearLocalCache(firestore),
  );
}

/// The daily topics on Android, when the summary service is set. A phone that
/// cannot run them still gets the rest of the app.
Future<DigestPlatform?> _startDigest(AppConfig config) async {
  if (kIsWeb ||
      defaultTargetPlatform != TargetPlatform.android ||
      _serviceUrl(config) == null) {
    return null;
  }
  try {
    final platform = AndroidDigestPlatform();
    await platform.start();
    return platform;
  } on Object catch (error) {
    debugPrint('Daily topics are off: $error');
    return null;
  }
}

/// Reads `HH:mm`; 20:00 when [text] is not a time.
({int hour, int minute}) parseDigestTime(String text) {
  final match = RegExp(r'^([01]?\d|2[0-3]):([0-5]\d)$').firstMatch(text);
  return match == null
      ? (hour: 20, minute: 0)
      : (hour: int.parse(match[1]!), minute: int.parse(match[2]!));
}

Uri? _serviceUrl(AppConfig config) {
  final url = Uri.tryParse(config.summaryApiUrl ?? '');
  return url == null || url.host.isEmpty || !url.scheme.startsWith('http')
      ? null
      : url;
}

/// The daily topics client for [config]; null when no valid URL is set.
DigestWriter? digestWriterFor(AppConfig config) {
  final url = _serviceUrl(config);
  return url == null
      ? null
      : WorkerDigestWriter(endpoint: url, client: http.Client());
}

/// The lesson service client for [config]; null when no valid URL is set.
WorkerLessonService? lessonServiceFor(AppConfig config) {
  final url = _serviceUrl(config);
  return url == null
      ? null
      : WorkerLessonService(
          endpoint: url,
          client: http.Client(),
          reader: HttpArticleReader(createSafeHttpClient()),
        );
}

/// Lessons on Android, when the service is set. A phone that cannot play them
/// still gets the rest of the app.
Future<({Lessons lessons, Topics topics})?> _startLessons(
  AppConfig config,
) async {
  final service = lessonServiceFor(config);
  if (kIsWeb ||
      defaultTargetPlatform != TargetPlatform.android ||
      service == null) {
    return null;
  }
  try {
    final support = await getApplicationSupportDirectory();
    return (
      lessons: (
        service: service,
        store: FileLessonStore(Directory('${support.path}/lessons')),
        player: await JustAudioLessonPlayer.start(),
      ),
      topics: (
        service: service,
        store: FileTopicStore(Directory('${support.path}/topics')),
      ),
    );
  } on Object catch (error) {
    debugPrint('Lessons are off: $error');
    return null;
  }
}

/// Runs [bootstrap] and returns the app, or [BootstrapErrorApp] if startup
/// failed.
Future<Widget> bootstrapApp({
  AppConfig config = const AppConfig.fromEnvironment(),
  FirebaseInitializer initializeFirebase = _initializeFirebase,
  KeychainConfigurer configureKeychain = configureSharedKeychain,
}) async {
  try {
    final deps = await bootstrap(
      config: config,
      initializeFirebase: initializeFirebase,
      configureKeychain: configureKeychain,
    );
    return BookmarkApp(deps: deps);
  } on Object catch (error) {
    return BootstrapErrorApp(error: error);
  }
}

/// Shown instead of the app when startup fails.
class BootstrapErrorApp extends StatelessWidget {
  /// Creates the error app for [error].
  const BootstrapErrorApp({required this.error, super.key});

  /// What went wrong.
  final Object error;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Bookmarks',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    themeMode: ThemeMode.system,
    home: Builder(
      builder: (context) {
        final theme = Theme.of(context);
        return Scaffold(
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 64,
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Bookmarks could not start',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Check the Firebase configuration (see app/README.md) '
                        'and restart the app.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      SelectableText(
                        '$error',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
