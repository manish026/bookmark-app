# iOS Share Extension

The `ShareExtension` target (bundle id `dev.bookmarkinbox.app.ShareExtension`)
saves a shared web link straight to Firestore when a session exists, or
queues it in the App Group inbox otherwise. Sign-in is optional, so the inbox
is a normal outcome in guest mode. Design: spec sections 6.4 and 6.10.

## What is in the repo

| Piece | Location |
|---|---|
| Extension UI and entry point | `ios/ShareExtension/ShareViewController.swift` |
| Firebase wiring and item loading (shared with macOS) | `ios/ShareExtension/ShareEnvironment.swift` |
| Logic: normaliser, id hash, source, REST client, inbox, coordinator | `native/BookmarkShareCore` (run `swift test` there) |
| Inbox MethodChannel `dev.bookmarkinbox.app/inbox` `drainBegin` / `drainCommit` | `ios/Runner/InboxChannel.swift`, registered in `AppDelegate.swift` |
| Entitlements | `ios/Runner/Runner.entitlements`, `ios/ShareExtension/ShareExtension.entitlements` |
| Script that added the target | `native/tools/add_share_extension.rb ios` (idempotent) |

Dependencies: `BookmarkShareCore` is a local Swift package. `FirebaseAuth` and
`FirebaseCore` come from `firebase-ios-sdk` through Swift Package Manager,
pinned to **exactly 13.1.1**, the same version FlutterFire's SPM packages pin.
When FlutterFire is upgraded, change `FIREBASE_SDK_VERSION` in the script and
the package requirement in Xcode to match, or package resolution fails.

Builds verified without an Apple account:
`flutter build ios --simulator --no-codesign` (the app embeds `PlugIns/ShareExtension.appex`)
and `xcodebuild -scheme ShareExtension -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build`.

## Steps that need the Apple Developer account

1. **Pick the team.** In Xcode, open `ios/Runner.xcworkspace`. Under Signing &
   Capabilities, select your team for **both** `Runner` and `ShareExtension`,
   in all configurations. Signing is already Automatic. `DEVELOPMENT_TEAM` is
   intentionally empty until then.
2. **App Group.** Automatic signing registers `group.dev.bookmarkinbox.app` for
   both bundle ids. Check that both targets show the group ticked under
   App Groups.
3. **Keychain Sharing.** Both targets have the group
   `$(AppIdentifierPrefix)dev.bookmarkinbox.app.shared`. The Flutter app must
   pass the resolved string to `configureSharedKeychain` (package `auth`).
   That string is `<TEAMID>.dev.bookmarkinbox.app.shared`, for example
   `ABCDE12345.dev.bookmarkinbox.app.shared`. The extension reads the same
   value from its Info.plist key `BookmarkKeychainAccessGroup`. If the two
   differ, the extension sees no user and every share is queued.
4. **GoogleService-Info.plist.** In the Firebase console, register the Apple
   app `dev.bookmarkinbox.app` and download its plist. Add the file to **both**
   the `Runner` and `ShareExtension` targets. See
   `ShareExtension/README_GoogleService-Info.md`. If the iOS API key is
   restricted by bundle id, also allow `dev.bookmarkinbox.app.ShareExtension`,
   because the extension calls Secure Token with that bundle id.
5. **Firestore rules** must allow the extension's write. It calls
   `documents:commit` with the precondition `currentDocument.exists = false`
   and writes exactly these fields:
   - `url`, `normalizedUrl`, `source`, `metadataStatus = "pending"`,
     `status = "unread"` and `savedFrom = "share"` (all strings)
   - `metadataAttempts = 0` and `schemaVersion = 1` (integers)
   - `createdAt` and `updatedAt` as server `REQUEST_TIME` transforms

   An HTTP 409 or 412 / `ALREADY_EXISTS` response means a duplicate. The extension
   treats that as success and leaves the document untouched.

## Testing on a device

1. `flutter run` on the device and sign in with Google.
2. In Safari, open a page, tap Share, then **Bookmark Inbox** (on first use,
   enable it under "More").
3. Expected result: "Saved ✓", and the bookmark appears on other signed-in
   devices with `metadataStatus: pending`.
4. Turn on Airplane Mode and share again. Expected: "Saved, will sync". When
   you next open the app, it calls `drainBegin`, stores the link, then
   `drainCommit`.
5. Sign out (guest mode) and share. Expected: "Saved ✓", the same as a
   synced save, with no mention of signing in. The link is in the inbox with no
   `uid`; the app imports it into the guest store on next launch or foreground.
6. Share text that contains a link (for example from Notes). The extension
   saves the first http(s) URL in the text.

## Guest mode behaviour

Outcomes (`ShareSaveResult` in `BookmarkShareCore`):

| Outcome | When | User sees | Inbox `uid` |
|---|---|---|---|
| `.saved` | Written to Firestore (409/412 duplicate too) | "Saved ✓" | none (the entry written first is removed again) |
| `.savedLocally(.guest)` | No session: no Firebase user in the shared keychain group, "no current user", or `GoogleService-Info.plist` missing | "Saved ✓" | omitted |
| `.savedLocally(.offline)` | Session exists, token refresh or request failed on the network | "Saved, will sync" | real uid |
| `.savedLocally(.writeFailed)` | Session exists, Firestore returned an HTTP error | "Saved, will sync" | real uid |
| `.invalid` | No http(s) URL | "No web link found to save" | n/a |

Guest detection needs no network and surfaces no Firebase error: a missing
plist skips Firebase initialisation entirely. The inbox JSON line is
`{url, queuedAt, uid?}`; `uid` is omitted for guest saves, which matches the
`drainBegin` item shape in `packages/bookmarks_data/FIRESTORE_SCHEMA.md` (old
lines without `uid` still drain). Lines also carry an entry `id`, used only by
the extension and never sent to Dart.

Without the plist or the team, every share is expected to take the inbox
path as a guest save. The runtime behaviour has not been verified yet: no extension has been
run. If the App Group container is unavailable, the extension reports
"Couldn't save this link". In that case `drainBegin` returns no items,
because a missing inbox directory is treated as empty.

## Known limits

- When a link is shared again, the existing document is left as it is.
  `updatedAt` is not bumped, so security rules don't need to allow updates
  from the extension.
- Every share is written to the inbox first, before the token fetch and the
  Firestore request (up to about 18 s together), so killing the extension
  mid-network never loses it. After a successful write the extension removes
  its own entry by id. If the app drained it in the meantime, the app re-saves
  the same document id, which is harmless. The entry is tagged with the uid
  stored in the shared keychain at share time.
- Draining is two-phase (`drainBegin`, then `drainCommit` once Dart has stored
  the items), so nothing is deleted before Dart has it. Delivery is
  at-least-once. See the channel contract in
  `packages/bookmarks_data/FIRESTORE_SCHEMA.md`.
