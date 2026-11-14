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

  /// Drops everything Firestore cached on this device so the next user
  /// cannot see the previous user's data (design 6.3). This also deletes
  /// writes the server never received, so call it only after a sign-out the
  /// user confirmed through `SignOutSafely`, which first copies them into
  /// the pending queue and skips the clear while another account still has
  /// unsent writes in the cache.
  ///
  /// Terminates the instance, then clears its persisted cache.
  /// `clearPersistence` fails if anything used Firestore after `terminate`
  /// (the instance restarts lazily), so the app tears the signed-in scope
  /// down before calling this. A failed clear is reported to [log]
  /// (default `debugPrint`) and
  /// retried once, terminating again first; a second failure is logged and
  /// left (sign-out has already happened and must not fail here; the data
  /// stays protected by the rules per uid).
  ///
  /// The instance stays usable afterwards on mobile and macOS: terminating
  /// drops the native client, and the next call lazily rebuilds it from the
  /// settings [configure] stored on the Dart instance (including the
  /// emulator host). On web the call does nothing: [configure] disables
  /// persistence there, so the cache is memory-only and evicted when the
  /// signed-in scope's listeners go away, while a terminated web instance
  /// cannot be reused until a reload.
  ///
  /// [isWeb] exists for tests; it defaults to the real platform.
  static Future<void> clearLocalCache(
    FirebaseFirestore firestore, {
    bool isWeb = kIsWeb,
    void Function(String message)? log,
  }) async {
    if (isWeb) return;
    for (var attempt = 1; attempt <= 2; attempt++) {
      try {
        await firestore.terminate();
      } on Object catch (_) {
        // Already terminated or never started; clearing below may still work.
      }
      try {
        await firestore.clearPersistence();
        return;
      } on Object catch (error) {
        (log ?? debugPrint)(
          'Firestore cache clear failed (attempt $attempt of 2): $error. '
          '${attempt == 1 ? 'Retrying.' : 'The cache is kept.'}',
        );
      }
    }
  }
}
