/// Build-time configuration read from `--dart-define` values.
///
/// See app/README.md for the full reference.
class AppConfig {
  /// Creates a config with explicit values (tests, e2e).
  const AppConfig({
    this.useEmulator = false,
    this.emulatorHost = 'localhost',
    this.authEmulatorPort = 9099,
    this.firestoreEmulatorPort = 8080,
    this.googleClientId,
    this.googleServerClientId,
    this.keychainGroup,
    this.summaryApiUrl,
    this.digestTime = '20:00',
  });

  /// Reads every value from `--dart-define`. Empty strings mean "unset".
  const AppConfig.fromEnvironment()
    : useEmulator = const bool.fromEnvironment('USE_EMULATOR'),
      emulatorHost = const String.fromEnvironment(
        'EMULATOR_HOST',
        defaultValue: 'localhost',
      ),
      authEmulatorPort = const int.fromEnvironment(
        'AUTH_EMULATOR_PORT',
        defaultValue: 9099,
      ),
      firestoreEmulatorPort = const int.fromEnvironment(
        'FIRESTORE_EMULATOR_PORT',
        defaultValue: 8080,
      ),
      googleClientId = const String.fromEnvironment('GOOGLE_CLIENT_ID') == ''
          ? null
          : const String.fromEnvironment('GOOGLE_CLIENT_ID'),
      googleServerClientId =
          const String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID') == ''
          ? null
          : const String.fromEnvironment('GOOGLE_SERVER_CLIENT_ID'),
      keychainGroup = const String.fromEnvironment('KEYCHAIN_GROUP') == ''
          ? null
          : const String.fromEnvironment('KEYCHAIN_GROUP'),
      summaryApiUrl = const String.fromEnvironment('SUMMARY_API_URL') == ''
          ? null
          : const String.fromEnvironment('SUMMARY_API_URL'),
      digestTime = const String.fromEnvironment(
        'DIGEST_TIME',
        defaultValue: '20:00',
      );

  /// Local time of the daily topic notification, `HH:mm`.
  final String digestTime;

  /// Base URL of the summary Worker (`worker/`); null turns summaries off.
  final String? summaryApiUrl;

  /// Point Auth and Firestore at the local Firebase emulators.
  final bool useEmulator;

  /// Emulator host. The Android emulator reaches the host machine at
  /// `10.0.2.2`.
  final String emulatorHost;

  /// Auth emulator port (firebase/firebase.json).
  final int authEmulatorPort;

  /// Firestore emulator port (firebase/firebase.json).
  final int firestoreEmulatorPort;

  /// OAuth client id for iOS/macOS when not read from
  /// `GoogleService-Info.plist`.
  final String? googleClientId;

  /// Web OAuth client id; required by Google sign-in on Android.
  final String? googleServerClientId;

  /// Keychain access group shared with the iOS/macOS share extension, e.g.
  /// `<TEAMID>.dev.bookmarkinbox.app.shared`.
  final String? keychainGroup;
}
