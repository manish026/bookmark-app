import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// One-time Firestore configuration. Call before any other Firestore use.
abstract final class FirestoreBootstrap {
  /// Applies settings to [firestore].
  ///
  /// Mobile and macOS get persistence with an unlimited cache so unsynced
  /// saves survive restarts. Web is read-mostly and runs without persistence
  /// (no multi-tab cache conflicts) and with long-polling auto-detection.
  ///
  /// Pass [emulatorHost] and [emulatorPort] to use the Firestore emulator.
  /// [isWeb] exists for tests; it defaults to the real platform.
  static void configure(
    FirebaseFirestore firestore, {
    String? emulatorHost,
    int? emulatorPort,
    bool isWeb = kIsWeb,
  }) {
    firestore.settings = isWeb
        ? const Settings(
            persistenceEnabled: false,
            webExperimentalAutoDetectLongPolling: true,
          )
        : const Settings(
            persistenceEnabled: true,
            cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
          );
    if (emulatorHost != null && emulatorPort != null) {
      firestore.useFirestoreEmulator(emulatorHost, emulatorPort);
    }
  }
}
