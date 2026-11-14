/// Accounts whose writes may exist only in this device's local cache because
/// they were signed out without a confirmed sign-out (revoked token, auth
/// error): Firestore keeps their unsent writes per user and uploads them
/// when that account signs in again, so the cache must not be cleared until
/// then (design 6.3). Persisted on the device.
abstract interface class UnsyncedAccountsStore {
  /// Every marked uid.
  Future<Set<String>> load();

  /// Marks [uid].
  Future<void> add(String uid);

  /// Unmarks [uid].
  Future<void> remove(String uid);
}

/// Ids of bookmarks deleted by a uid whose delete the server has not
/// confirmed yet. A cleared cache drops the delete, so these are replayed
/// at that account's next sign-in (design 6.3). Persisted on the device.
abstract interface class PendingDeletesStore {
  /// Unconfirmed deletes of [uid].
  Future<Set<String>> idsFor(String uid);

  /// Records a delete of [id] by [uid].
  Future<void> add(String uid, String id);

  /// Forgets the delete of [id] by [uid].
  Future<void> remove(String uid, String id);
}

/// Ids of guest bookmarks the backend permanently refused during a guest
/// migration. They stay in the guest store and are not sent again (design
/// 6.10). Persisted on the device.
abstract interface class SkippedGuestLinksStore {
  /// The remembered ids.
  Future<Set<String>> load();

  /// Replaces the remembered ids with [ids].
  Future<void> save(Set<String> ids);
}
