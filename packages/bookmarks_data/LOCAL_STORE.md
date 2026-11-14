# Guest store and migration contract

Guest mode (design 6.10) keeps bookmarks on the device through
`LocalBookmarkRepository`, which implements the same `BookmarkRepository`
interface as `FirestoreBookmarkRepository`.

## Storage
- One SharedPreferences string, key `guest_bookmarks_v1` (configurable).
- Value: JSON list of objects. Fields are the `BookmarkMapper` map plus `id`,
  with `createdAt`/`updatedAt` as ISO-8601 UTC strings and enums by name.
  `isFavorite` (true only; omitted when false) and `tags` (list of strings;
  omitted when empty) follow the same rules as in Firestore.
- Parsing reuses `BookmarkMapper.fromMap`: unknown enum values and wrong types
  fall back to defaults, entries without an id or url are skipped, and a blob
  that is not valid JSON is treated as empty (the next write replaces it).
- Every operation is serialised and starts with `SharedPreferences.reload()`
  plus a fresh parse of the persisted blob, so a second browser tab (or
  instance) is never overwritten with a stale copy. Writes apply upsert /
  delete / applyMetadata to that FRESH state (a delete from another tab
  cannot be resurrected), persist, and only then update the in-memory snapshot
  and emit to `watchBookmarks`. The queue and prompt store reload the same way.
  Serialisation is per instance; two tabs writing within the same few
  microseconds can still race (no cross-tab lock), but sequential saves from
  different tabs always merge.
- Order is `createdAt` descending, then id. `fetchPage` cursors are integer
  offsets; any other cursor type is `Unknown`.
- Semantics match Firestore: `upsert` on an existing id keeps `createdAt` and
  filled fields (including `isFavorite`, `tags`, `status`) and only bumps
  `updatedAt`; `applyMetadata` fills nulls only; `setFavorite` / `setStatus`
  / `setTags` are read-modify-writes on the fresh state that change that one
  field plus `updatedAt` (`NotFound` for a missing id; `setTags` with more
  than 20 tags or an empty, over-40-character or line-break tag is
  `InvalidInput`);
  deleting a missing id is Ok. `waitForPendingWrites` is immediately Ok.

## Migration (`MigrateGuestBookmarks`)
1. Page through every local bookmark (follow `nextCursor` until null).
2. `remote.upsert` each one. Deterministic ids dedupe; an existing remote item
   keeps its `createdAt` and fields (including its own `isFavorite`, `tags`
   and `status`: the guest copy's values are NOT merged in, only `updatedAt`
   is bumped), a new one keeps its local `createdAt`, `isFavorite`, `tags`
   and `status`.
3. `remote.waitForPendingWrites()`.
4. Only if steps 2 and 3 fully succeeded, delete the migrated ids locally.
Any failure returns the `Failure` and deletes nothing, so a later retry is safe.
The pending queue tag for guest-mode flushes is `guestUid` (`__guest__`).

## Native share inbox (`SharedPreferencesPendingQueue.drainNativeInbox`)
Two-phase on channel `dev.bookmarkinbox.app/inbox`: `drainBegin` (no args)
returns `{token, items: [{url, queuedAt(ms), uid?}]}`. All items are enqueued
(uid from the item else the caller's; identical url+uid dedupes), and only then
`drainCommit {token}` is sent. If any enqueue throws, nothing is committed and
the native side re-delivers next time. Malformed items are skipped (logged);
a missing plugin is a no-op.

## Sign-in prompt state
`SharedPreferencesPromptStateStore` stores `SignInPromptState` as JSON under
`signin_prompt_state_v1`; a missing or corrupt value loads as the defaults.
