# Bookmark App — Design

Date: 2026-11-14
Status: Draft for approval (not yet built)

## 1. Intent and why

The owner saves links in many places: YouTube Watch Later, Reddit saved, Instagram saved, Substack bookmarks, X bookmarks. Because they are scattered, saved items are forgotten, and are only rediscovered by accident, at which point they turn out to have mattered.

Build one app that is a single inbox for everything worth reading later. From any app, the owner taps Share, picks this app, and the link is stored with metadata (title, thumbnail, description, source site) in a list. The list follows the owner across devices.

Success means: sharing a link from any supported app takes two taps and returns you to the source app immediately, and the link shows up on every signed-in device with a recognisable title and thumbnail. On every platform, including the iOS and macOS share sheets, the bookmark reaches Firestore and appears on the owner's other signed-in devices within seconds of sharing, without the main app being opened. The only exceptions are being offline or a signed-out/expired session, where the link is kept in a local fallback inbox and synced as soon as the main app next runs (see 6.4). Metadata may arrive a little later than the bookmark itself.

## 2. Goals, non-goals, anti-goals

### Goals
- Apps for Android, iOS, macOS and web from one Flutter codebase.
- Save via the system share sheet on Android, iOS and macOS, plus an in-app Add button (paste a URL) on all platforms including web.
- Web: read the list, open links, and add via the Add button. Web has no share-sheet entry.
- **Value first, sign-in optional (owner decision, supersedes the original "sign-in gate").** The app is fully usable without an account: the owner saves and reads links in guest mode (stored on the device) and reaches the "aha" moment (a shared link appearing as a rich card) before ever seeing a sign-in screen. Google sign-in is offered afterwards as the way to sync across devices and not lose links. Firestore is only ever touched after login, and signing in uploads the guest bookmarks to the account (see 6.10).
- Metadata (title, image, description, site name) stored with each bookmark and shown as a list.
- A scalable architecture with enforced layer boundaries, good code quality, tests and CI.
- First deliverable is a working skeleton, not a feature-complete app.

### Non-goals (v1)
- Resurfacing, reminders, "read next" suggestions. The model leaves room for them (see 6.2) but nothing is built.
- Importing existing saves from YouTube, Reddit, Instagram, Substack or X.
- Folders, tags, search, full-text article storage, read/unread tracking beyond a single status field reserved in the model.
- Sharing lists with other users, teams, public links.
- Backend server code. No Cloud Functions in v1.
- Other sign-in providers (Apple, email). Note: Apple's App Store rule requiring Sign in with Apple when other third-party sign-in exists must be checked before any iOS App Store release (see 9).

### Anti-goals (a failure even if it technically works)
- Saves that are lost or silently dropped because of a failed metadata fetch, being offline, or being signed out.
- Any read or write of Firestore before the user has authenticated.
- Layer leakage, such as UI importing Firestore types, that makes a later backend or cache swap require rewrites.
- A share flow that is slow or blocks on network.

## 3. Constraints

- Framework: Flutter (owner's choice, after comparing with Kotlin Multiplatform; Flutter was chosen because FlutterFire is first-party on all four targets).
- Backend: Firebase Auth (Google provider) and Cloud Firestore. No other server.
- The Share extensions on iOS and macOS are native Swift targets with strict time and memory limits. Flutter cannot be the share UI there. They save the URL and exit.
- Web cannot fetch arbitrary pages because of CORS. Web therefore does not fetch metadata.
- Instagram, X and often Reddit return login walls or minimal HTML to unauthenticated fetches. Metadata for these will frequently be partial.
- Firestore offline persistence behaves differently per platform (see 6.3).
- Not currently a git repository. Initialise one before implementation begins.

## 4. Approaches considered

Framework (decided in conversation): KMP with Compose Multiplatform versus Flutter. KMP would need a third-party Firebase wrapper, has no official JVM desktop Firebase SDK, and Compose for Wasm is still beta. Flutter has first-party Firebase on all four targets and a real macOS target. **Chosen: Flutter.**

Code structure:
- **A. Feature-first, single package.** Fastest start; boundaries are convention only and erode.
- **B. Workspace of Dart packages (pub workspaces).** Compiler-enforced boundaries; metadata fetcher is an isolated, replaceable package. Slightly more setup. **Chosen.**
- **C. Firestore offline cache only, no abstraction.** Least code, but ties UI to Firestore and has weak web persistence. Rejected.

Metadata fetching:
- **On-device (chosen for v1).** No backend, no billing plan, instant. Limited on bot-blocking sites and absent on web.
- **Cloud Function.** Better coverage and retries, requires the Blaze plan and a server. Deferred; the metadata package exposes an interface so it can be added later as a fallback without touching callers.

Local storage:
- **Firestore's built-in offline persistence behind a repository interface (chosen).** One less database.
- **Drift/SQLite cache.** Deferred. The repository interface allows it to be added later.

## 5. Decisions

These were decided by the owner in conversation: Flutter; four platforms; Google sign-in gate; Firestore sync only after login; share sheet on Android, iOS and macOS; Add button on all platforms; web can read, open and add via the Add button; skeleton first; architecture and code quality are first-class.

Later owner decision (same day): the app must follow a UX/growth flow that delivers the aha moment first and asks for sign-in afterwards, and sign-in must be optional. Details and the author's calls are in 6.10.

Decisions made by the author (owner has not individually confirmed): package workspace layout, Riverpod, go_router, freezed, sealed `Result` errors, on-device metadata, Firestore offline persistence, no resurfacing in v1, the data model in 6.2, the share-handoff design in 6.4, and the lint and CI setup.

Prerequisites and accounts (owner's answer: "apart from the dev account, do the rest yourself"):
- **Apple Developer account:** owner provides. Needed for device-testing the iOS and macOS share extensions (App Group provisioning) and for signing. Until it exists, iOS and macOS work is limited to code that builds and runs on the simulator without the share extension's App Group; the share-extension verification waits on it.
- **Firebase project, OAuth clients, bundle IDs, App Group ID:** the builder sets these up. Creating the Firebase project and logging in to the Firebase CLI happens under the owner's Google account, so the builder asks the owner at that moment (it is an outward-facing action) instead of doing it unprompted.
- **Bundle ID (author's call):** `dev.bookmarkinbox.app` as a placeholder for Android applicationId, iOS and macOS bundle IDs (extensions use `.ShareExtension` suffix); App Group `group.dev.bookmarkinbox.app`. Bundle IDs are hard to change after a store release, so the owner should confirm or replace this before the first release. Safe to change any time before then.
- **Apple sync latency (owner's decision):** the owner requires bookmarks shared from iOS and macOS to appear immediately on other devices; delayed sync was rejected as bad UX. The share extensions therefore write to Firestore directly (design in 6.4). The App Group inbox remains only as an offline/failure fallback.

## 6. Design

### 6.1 Repository layout

```
bookmark/
  pubspec.yaml                 # workspace root
  analysis_options.yaml        # strict lints shared by all packages
  .github/workflows/ci.yaml    # analyze, test, format check
  firebase/
    firestore.rules            # versioned and tested
    firestore.indexes.json
    firebase.json
  app/                         # Flutter app: platform runners, DI wiring, routing, theme
    lib/ android/ ios/ macos/ web/
    ios/ShareExtension/        # Swift target
    macos/ShareExtension/      # Swift target
  packages/
    core/                      # Result/Failure types, logging, clock, URL normalisation, constants
    bookmarks_domain/          # entities, repository interfaces, use cases. Pure Dart.
    bookmarks_data/            # Firestore implementation, DTO <-> entity mappers, pending queue
    metadata/                  # MetadataFetcher interface + HTTP/HTML implementation
    auth/                      # AuthRepository interface + FlutterFire Google implementation
    features_bookmarks/        # list, add, detail UI + Riverpod providers
    features_auth/             # sign-in screen, auth gate
```

Dependency rules (enforced by each package's `pubspec.yaml`; a violation fails to compile):
- `bookmarks_domain` depends only on `core`. It may not import Flutter or Firebase.
- `*_data`, `auth` and `metadata` implement interfaces defined in `*_domain` or `core`.
- `features_*` depend on domain interfaces only, never on data packages.
- Only `app` depends on everything and wires implementations to interfaces.

### 6.2 Data model

Firestore path: `users/{uid}/bookmarks/{bookmarkId}`

Bookmark fields:

| Field | Type | Notes |
|---|---|---|
| `id` | string | document id; for dedupe this is a hash of the normalised URL (see below) |
| `url` | string | original shared URL |
| `normalizedUrl` | string | tracking params stripped, host lowercased, fragment removed |
| `source` | string | enum: youtube, reddit, instagram, substack, x, web, other (derived from host) |
| `title` | string? | from metadata |
| `description` | string? | from metadata |
| `imageUrl` | string? | from metadata (hotlinked, not stored) |
| `siteName` | string? | from metadata |
| `metadataStatus` | string | `pending`, `complete`, `partial`, `failed` |
| `status` | string | `unread` (default), `read`, `archived`. Archive sets `archived`; restoring from the archive sets `unread`. |
| `isFavorite` | bool? | optional; written only when true (clearing removes the field) |
| `tags` | list<string>? | optional; at most 20 normalised tags of 1..40 characters; written only when non-empty |
| `createdAt` | timestamp | server timestamp |
| `updatedAt` | timestamp | server timestamp |
| `savedFrom` | string | `share`, `add`, platform tag, for diagnostics |
| `schemaVersion` | int | starts at 1 |

Dedupe: document id = SHA-256 of `normalizedUrl`, so saving the same link twice updates one document instead of creating a duplicate. Saving a duplicate does not reset `createdAt`.

Saving a duplicate also keeps `isFavorite`, `tags` and `status`.

Room for later features without migration: `status`, `schemaVersion`, and per-user documents leave space for `remindAt`, `readAt`. `isFavorite` and `tags` were added this way: optional, additive fields read tolerantly (missing or wrong-typed values become false / empty), so `schemaVersion` stays 1 and older documents and the share extension's writes (which never include them) stay valid.

Views and filters (Library = not archived, Unread, Favourites = favourite and not archived, Archive), source and tag filters, text search (every whitespace-separated term must appear, case-insensitively, in title, description, site name, url or a tag) and sort (by `createdAt`, ties by id) are pure functions in `bookmarks_domain` (`BookmarkFilter`, `tagCounts`, `unreadCount`, `sourcesPresent`) applied to the loaded list; they need no Firestore query or index. Tags are normalised by `TagNormalizer` (trim, strip one leading `#`, commas to spaces, collapse whitespace, lowercase; empty or over 40 UTF-16 code units dropped; deduped, at most 20).

Scale notes: the per-user subcollection keeps writes spread across documents with no hot spots. Reads are paged. The list query is `orderBy(createdAt, desc).limit(page)` with a cursor, which needs only the default single-field index.

### 6.3 Sync and offline behaviour

- The UI reads exclusively through `BookmarkRepository`, which returns a `Stream<List<Bookmark>>` and paged fetches.
- Firestore offline persistence is enabled on Android, iOS and macOS. On web, persistence is enabled with single-tab semantics or left off; the web client is read-mostly, so this is acceptable. Add on web requires connectivity.
- Nothing touches Firestore until `AuthRepository` reports a signed-in user. The Firestore instance is only reachable through a provider that depends on the authenticated uid.
- Sign-out never drops unsynced saves (author's call). Pending queue entries (including App Group inbox items drained into it) are tagged with the uid that was active when they were saved. On sign-out the app first counts unsynced changes from the cache; it then waits for Firestore's pending writes to flush (`waitForPendingWrites`, only about 2 seconds when the count is already above zero, otherwise up to 10) and drains the queue; if unsynced changes remain (offline or failed), the user is warned ("N changes haven't synced yet") and must confirm. Confirmed leftovers stay in the local queue tagged to their uid and are flushed the next time that same user signs in; they are never uploaded to a different account. Before signing out, every document whose write is still only in Firestore's local cache (`hasPendingWrites`, read from the cache only) is copied into the queue tagged with the uid, and the warning counts those, the uid's queue entries and its unconfirmed deletes.
- **Unconfirmed deletes.** A delete the server has not confirmed is recorded per uid on the device (a small persisted list) and removed once the server answers it; saving or restoring the same bookmark cancels it. Clearing the cache drops the delete itself, so the recorded deletes are issued again at that account's next sign-in, and the bookmark does not come back from the server. Offline edits of title or description of an existing bookmark are not exported separately: the queue carries the URL, and metadata enrichment derives those fields again.
- **When the cache is cleared.** Only after the copy succeeded, and only while no other account is marked as having unsent writes in the cache (below), does a confirmed sign-out clear the Firestore cache (terminate, then `clearPersistence`). Before the clear the app tears the signed-in scope down (one frame of splash), so enrichment and guest migration cannot restart Firestore between terminate and `clearPersistence`; a failed clear is logged and retried once, and while it runs no session scope is built. If the copy failed, the cache is kept and the account is marked.
- **Sign-outs the user did not confirm.** A revoked token or auth error never clears the cache: Firestore keeps that account's unsent writes (per user) and uploads them when it signs in again. The app marks such an account on the device. While any other account is marked, a confirmed sign-out still copies its own unsent writes to the queue and signs out, but skips the clear, because the copy can only reach the signing-out user's writes and clearing would delete the marked account's. Firestore's cache then keeps both accounts' data until the marked account signs in again; once its pending writes reached the server, the mark is removed and the next confirmed sign-out clears the cache as usual. A revocation that only surfaces at a cold start (the app never saw that account signed in) cannot be marked.
- Writes are optimistic and local-first: the bookmark appears immediately with `metadataStatus: pending`, then updates when metadata arrives.
- Conflict policy: last write wins per field. Metadata updates only fill fields that are null, so they never overwrite anything a future edit feature sets.

### 6.4 Save flow and share handoff

All entry points reduce to one use case: `SaveBookmark(url, savedFrom)`.

1. Validate and normalise the URL (http/https only; anything else is rejected with a typed failure).
2. If signed in: write the document immediately with `metadataStatus: pending`, then call `MetadataFetcher`, then update the document. A fetch failure sets `failed` or `partial`; the bookmark is kept in every case.
3. If not signed in (guest mode): save the bookmark into the local guest store (6.10) exactly like a signed-in save, minus Firestore. The pending queue is only for URLs that could not be saved yet (for example App Group inbox items drained while a session switch is in progress) and for uid-tagged leftovers (6.3).

Entry points:
- **Android:** an intent filter for `ACTION_SEND` / `text/plain` on the main Flutter activity, delivering the shared text to Dart through a shared-intent plugin.
- **iOS and macOS (immediate sync, per owner's requirement):** a native Swift Share Extension that extracts the URL and writes the bookmark straight to Firestore, then dismisses. Design (author's call on the mechanism):
  - **Shared sign-in.** The app and extension share one Firebase Auth session through a keychain access group (the Flutter app calls `FirebaseAuth.instance.useUserAccessGroup(...)` on iOS and macOS; the extension uses the Firebase Auth Swift SDK configured with the same group). The extension never shows a login UI.
  - **Write path.** The extension gets the current user's ID token (the SDK refreshes it) and creates the document with the Firestore REST API to `users/{uid}/bookmarks/{id}`, with `metadataStatus: pending` and `savedFrom: share`. It uses REST instead of the Firestore SDK to keep memory and startup cost low inside the extension's limits. The same security rules apply as for any client.
  - **Same document as Dart.** The extension must produce the same normalised URL and the same document id (SHA-256 of the normalised URL) as the Dart code, or dedupe breaks. URL normalisation therefore has a shared fixture file of input/expected-output pairs, checked into the repo and run by both the Dart tests and the Swift extension's tests.
  - **Metadata.** The extension makes no metadata attempt in v1; it saves the bookmark first so the user sees it immediately on other devices. Any native client that has the app open sees the `pending` document arrive through its live stream and enriches it (see 6.5), so title and thumbnail typically appear within moments when any other device is running the app.
  - **Failure fallback.** If the extension is offline, has no valid session, or the write fails, it saves the URL to the App Group container (tagged with the uid if known) and shows a brief "saved, will sync" confirmation. The main app drains that inbox on launch and foreground into the normal pending queue (6.3, 6.4 step 3). Saves are never dropped.
  - **Signed-out case.** If there is no session, the extension saves to the inbox and tells the user to open the app to sign in.
  - macOS uses the same design with its own extension target, App Group and keychain access group entitlements.
- **Add button (all platforms):** paste/enter a URL, calls `SaveBookmark`. A clipboard-URL suggestion is a nice-to-have, not v1.
- **Web:** Add button only. Metadata is not fetched on web; web saves go in with `metadataStatus: pending` and are enriched by whichever native client next opens them (see 6.5).

### 6.5 Metadata

`MetadataFetcher.fetch(Uri) -> Result<Metadata, MetadataFailure>`

Implementation order per URL:
1. Known oEmbed or JSON endpoints where they are public and stable (YouTube oEmbed; Reddit `.json`). Kept in a small per-host strategy table so each can be added or removed independently.
2. Generic: GET with a browser-like User-Agent, a short timeout and a response size cap, then parse `og:*`, `twitter:*` and `<title>` tags from the head only.
3. Fallback: title is the host, and the status is `partial`.

Rules: strict timeouts, byte limit, redirect limit, https preferred, and block private and loopback address ranges so a shared link cannot make the device probe the local network.

Enrichment: on app start and on list load, native clients find bookmarks with `metadataStatus` of `pending` (web-added or interrupted) and retry, a few at a time, with a retry cap recorded to avoid loops on permanently blocked sites.

Images are hotlinked and cached with `cached_network_image`. They are not copied into storage in v1.

Known limitation: Instagram and X will often yield only partial metadata. That is accepted for v1. The `MetadataFetcher` interface is where a Cloud Function fallback would be added.

### 6.6 Auth

- `AuthRepository`: `Stream<AuthState>`, `signInWithGoogle()`, `signOut()`. Implemented with `firebase_auth` and `google_sign_in`.
- There is no auth gate at launch. The app opens straight into the bookmark list in guest mode; sign-in is a sheet/screen reached from the soft prompt or the menu (see 6.10). Firestore-backed screens and providers exist only inside a signed-in session scope.
- Platform setup (OAuth client IDs, iOS URL scheme, macOS keychain entitlement, Android SHA fingerprints) is part of the skeleton and documented in a setup README.

### 6.7 Security rules

```
match /users/{uid}/bookmarks/{id} {
  allow read, write: if request.auth != null && request.auth.uid == uid;
  // writes additionally validate: url is string <= 2048 chars, schemaVersion is int,
  // status/metadataStatus in allowed sets, no unknown large fields
}
```

Everything else is denied. Rules are in `firebase/firestore.rules` and covered by emulator-based tests run in CI.

As built: create and update share one validator (known keys only; required keys present; `url` and `normalizedUrl` up to 2048 characters with an http(s) scheme; enum fields in their sets, `status` in `unread`/`read`/`archived`; optional strings bounded; timestamps typed). Optional `isFavorite` must be a bool and optional `tags` a list of at most 20 strings of 1..40 characters without line breaks; the rules language has no loops, so each of the 20 positions is checked explicitly (cheap enough to stay under the 1000-expression evaluation limit, which a size/length check per element did not). Clients are never looser: the app counts UTF-16 code units and its repositories refuse more than 20 tags or an empty, over-40 or line-break tag with `InvalidInput`. On update `createdAt`, `url`, `normalizedUrl` and `source` are immutable; `isFavorite`, `tags`, `status`, the metadata fields and `updatedAt` may change.

### 6.8 State, errors, UI structure

- Riverpod for DI and state; each feature exposes providers backed by domain interfaces.
- go_router with the auth redirect.
- freezed for immutable entities and DTOs.
- Errors are values: use cases return `Result<T, Failure>` with sealed failure types (`InvalidUrl`, `Offline`, `Unauthenticated`, `Permission`, `Unknown`). UI maps failures to messages in one place. No raw exceptions cross a package boundary.
- UI: a single list screen (card = thumbnail, title, site and source chip, saved date), tap opens the URL externally, swipe or long-press deletes with undo, an Add floating action button, a sign-in screen, and empty, loading and error states. Material 3, light and dark. Adaptive layout (list on narrow, centred max-width column on wide).

### 6.9 Quality bar

- Lints: `very_good_analysis`-level rules, strict-casts, strict-inference, strict-raw-types, shared across packages.
- Tests: unit tests for URL normalisation, use cases, mappers, the metadata parser (fixture HTML for each target site), and the pending queue. Repository tests against the Firestore emulator. Widget tests for the list, add and sign-in states. No placeholder or skipped tests.
- CI (GitHub Actions): `dart format --set-exit-if-changed`, `flutter analyze`, `flutter test` across packages, and Firestore rules tests. Platform build checks for Android and web on every PR; iOS and macOS builds on macOS runners.
- Docs: a short architecture README in the repo, plus a setup guide for Firebase and each platform.

### 6.10 Guest mode, aha moment and sign-in prompting (owner decision; author's calls inside)

Principle: nothing is gated before the first successful save. Sign-in is a benefit offered after the owner has seen value, never a wall.

**First-run flow**
1. Launch opens the bookmark list directly (no splash gate, no sign-in screen). Empty state teaches the one gesture that matters: a three-step visual (open any app, tap Share, pick Bookmarks) plus a prominent "Paste a link" action, so the owner can reach the aha moment even without leaving the app.
2. The first save (share sheet or paste) appears immediately as a card, then fills in title, image and source. That is the aha moment. The save never waits on the network or an account.
3. Right after the first card has rendered with its metadata, a one-time, dismissible soft prompt appears ("Keep your links safe and on all your devices - Continue with Google" / "Not now"). It is a bottom sheet on mobile and an inline banner on wide layouts, never a blocking dialog.
4. "Not now" is respected. The prompt is re-offered at most 3 times, only after the 3rd, 10th and 25th save and not more than once per 7 days (persisted locally). A permanent "Sync across devices" entry stays in the overflow menu and a subtle banner can be dismissed for good.
5. Signing in is always optional. A guest can use the app indefinitely on one device.

**Guest storage (author's call)**
- A `LocalBookmarkRepository` implements the same `BookmarkRepository` interface, backed by `shared_preferences` as a single JSON document per store (works on every platform including web, no code generation). This is acceptable because guest data is small and short-lived; a SQLite/Drift implementation can replace it later behind the same interface if guests accumulate large lists.
- Document ids, normalisation, dedupe, metadata enrichment and undo behave identically to the Firestore repository. The enrichment runner and every feature screen work unchanged on top of whichever repository the current scope provides.
- On iOS and macOS, the share extension has no signed-in session in guest mode, so it takes the existing fallback path: it saves the URL to the App Group inbox and shows "Saved". The main app drains the inbox into the local store on launch and on foreground. Immediate cross-device sync only applies once the owner has signed in (per the earlier requirement). In guest mode there is nothing to sync to.
- Web: guest mode stores in the browser's local storage, so the Add button works without an account. Web keeps no share entry.

**Sign-in transition (guest -> account)**
- On the first sign-in on a device, all guest bookmarks are uploaded to `users/{uid}/bookmarks` with `upsert` (same deterministic ids, so an item already in the account is not duplicated and keeps its original `createdAt`). Only after Firestore confirms the writes (`waitForPendingWrites`) is the local guest store cleared. If the upload fails or is interrupted, the guest data stays and the upload retries at the next session start, when the app resumes, and at most every 60 seconds while signed in and guest links remain. Nothing is ever deleted before it is confirmed uploaded.
- The pending-share queue rules from 6.3 are unchanged: uid-tagged entries only flush into their own account; untagged entries flush into whichever account signs in.
- If the account already has bookmarks from another device, the owner sees the merged list.

**Sign-out (account -> guest)**
- Sign-out still runs the safe flow in 6.3 (flush, warn about unsynced items). Afterwards the app returns to guest mode; it does not copy synced bookmarks to the device. The guest store is normally empty then. Guest links whose upload never completed (failed, refused by the rules, or interrupted) stay the guest's own: they show in the guest list, the app says they are not in the account yet and will be added to the next account that signs in, and they upload once into that account. The sign-out confirmation says so ("Your synced links stay in your account. Sign in again to see them").

**What stays true**
- Firestore is never read or written, and no Firebase Auth state is required, until the owner chooses to sign in. The per-uid session scope from 6.3 only exists while signed in.
- Security rules and the data model are unchanged.

**Out of scope for this change**
- Analytics/experiment plumbing. The prompt policy lives behind a small `SignInPromptPolicy` class (inputs: save count, last prompt time, prompts shown, dismissed-forever flag) so it can be instrumented and tuned later without UI changes.

## 7. Skeleton scope (first deliverable)

In scope:
- Workspace and all packages above, compiling, with lints and CI.
- Firebase wired for all four targets, with Google sign-in working end to end.
- Auth gate and sign-in screen.
- Bookmark list backed by Firestore (live stream, paging, delete), with the Add button and `SaveBookmark` end to end, including dedupe.
- Metadata package with the generic Open Graph strategy and the YouTube oEmbed strategy; Reddit and others can follow.
- Share entry on Android (delivers a URL into `SaveBookmark`), and on iOS and macOS (extension writes the bookmark directly to Firestore with inbox fallback, shared-session auth, and the shared URL-normalisation fixture tests). This is built first, because it is the riskiest piece. The iOS and macOS parts can only be fully verified once the Apple Developer account exists.
- Firestore rules and emulator tests.
- Tests for domain, metadata parsing and mappers.

Out of scope for the skeleton: polish and branding, store listings, push notifications, resurfacing, search.

Build order (riskiest first): share paths on Android, iOS and macOS; then auth; then Firestore repository; then metadata; then UI polish and CI.

## 8. Left to the builder

- Exact package choices for the shared-intent plugin on Android and the App Group bridge, subject to the constraints in 6.4.
- Visual details of the list card and empty states.
- Exact retry and backoff numbers for metadata enrichment.
- Precise lint set and CI runner configuration.
- Whether macOS is distributed through the App Store or directly (affects sandbox entitlements only).
- Exact paging size.

## 9. Open risks and questions

- **Sign in with Apple:** if the iOS app ships to the App Store with Google sign-in, Apple's review guidelines may require offering Sign in with Apple. Not a skeleton blocker; must be decided before release.
- **Metadata coverage** on Instagram and X will be poor on-device. Mitigation is the deferred Cloud Function fallback.
- **iOS/macOS share extension plus Flutter** is the integration most likely to cost time, hence the build order. With direct Firestore writes it is also the most complex piece: keychain access-group sharing of the Auth session between Flutter app and extension, extension memory limits (roughly 120 MB on iOS), and token refresh inside a short-lived process. All of this needs a real device and a paid Apple Developer account to verify.
- **Duplicated logic in Swift:** URL normalisation and id hashing exist in both Dart and Swift. The shared fixture file (6.4) is what keeps them from drifting; it is a required test, not optional.
- **Fallback if the SDK-based Auth in the extension proves too heavy or unreliable:** store a refresh token in the shared keychain group and exchange it through the Secure Token REST endpoint. Builder may switch to this if needed without changing anything else in the design.
- **Web persistence:** Firestore web offline support is limited; accepted given web's read-mostly role.
- **Not a git repository:** initialise before implementation.

## 10. As built: notes and deviations from this design

Written after implementation and an independent review. Where this section and an earlier section disagree, this section describes the shipped behaviour.

- **Navigation and models (6.1, 6.8).** `go_router` and `freezed` are not used. Entities are hand-written immutable value classes (pure Dart, no code generation), and navigation is a single list screen hosted by `SessionHost`, which mounts either a guest scope or a signed-in scope for exactly one session at a time. There is no router redirect and no sign-in route; sign-in is a sheet.
- **Guest mode (6.10).** Implemented as designed, with one change: links the server refuses do not go to the next account. Guest bookmarks live in `LocalBookmarkRepository` (shared_preferences). On every signed-in session start and resume, `MigrateGuestBookmarks` uploads guest bookmarks in batches of 20 and deletes each batch's local copies as soon as Firestore confirmed that batch, so an interrupted run never leaves links the account already has. A refusal that arrives after the write was queued is found per document id (`rejectedAmong`), so it is not missed when another flush (a sign-out) consumed Firestore's one-time report. Items the server permanently refuses are remembered on the device, never sent again, and not counted as waiting; they stay in the guest list until removed. The once-per-minute retry runs only after a failure that can pass (offline, unknown, unauthenticated).
- **Share extension write order (6.4).** The iOS/macOS extension writes the App Group inbox entry FIRST, then attempts the Firestore write, and removes the entry after success. The main app drains the inbox in two steps (`drainBegin` returns a token and the items without deleting them; `drainCommit` deletes after the Dart side stored them), so a crash between steps re-delivers instead of losing shares. Saves are idempotent (deterministic id plus an "must not exist" precondition).
- **URL limits (6.2, 6.7).** `url` and `normalizedUrl` are limited to 2048 characters, enforced in BOTH normalisers (Dart and Swift) as well as the security rules, measured in UTF-16 code units (never looser than the rules). Hosts are lowercased ASCII-only; non-ASCII host characters are percent-encoded. The shared fixture (`packages/core/test/fixtures/url_normalization.json`) carries the expected normalised URL and bookmark id for every valid row and is asserted by both Dart and Swift.
- **Source values (6.2).** The `other` source is not used; unknown hosts are `web`. Metadata for unsupported sites falls back to the host name.
- **Paging (6.2).** The list grows the live stream's limit (50, then +50 per "load more") instead of using a Firestore cursor. `fetchPage` exists on the repository interface and is used by migration.
- **Timestamps (6.2).** The Dart client writes device-clock `createdAt`/`updatedAt`; the Swift extension uses server timestamps. Ordering across devices can drift by clock skew. Accepted for v1.
- **Metadata safety (6.5).** In addition to the host-literal checks, every fetch hop resolves the host name and refuses any private/loopback/link-local/reserved answer, then connects to the verified address. Thumbnail URLs are checked before storing and before rendering. Web does not fetch metadata.
- **Dev-only emulator sign-in.** With `USE_EMULATOR=true`, "Continue with Google" uses a fake Google token accepted only by the Firebase Auth emulator (`app/lib/dev/emulator_google_gateway.dart`). Debug Android builds allow cleartext HTTP to reach the emulators; release builds do not.
- **Cache clearing on sign-out (6.3).** Only a deliberate, confirmed sign-out clears Firestore's local cache, and unsent writes are first copied into the uid-tagged pending queue so they are never lost. Auth-error or revoked-token sign-outs keep the cache and mark the account; while another account is marked, no sign-out clears the cache (both accounts' data stay cached until the marked one returns). Unconfirmed deletes are recorded and replayed at the next sign-in; offline title/description edits are re-derived by enrichment. The signed-in scope is torn down before the clear, and a failed clear is logged and retried once.
- **Favourites, tags and archive (6.2, 6.7).** `Bookmark` has `isFavorite` and `tags`; `BookmarkRepository` has `setFavorite`, `setStatus` and `setTags` (use cases `SetFavorite`, `SetBookmarkStatus`, `SetTags`, the last one normalising with `TagNormalizer`). They are local-first like every write, change one field plus `updatedAt` (Firestore: a field-level update, so concurrent changes never undo each other; clearing deletes the field), keep `createdAt` and everything else, and return `NotFound` for a missing id. A re-save (dedupe) keeps all three. Guest migration creates new account documents with the guest copy's favourite, tags and status; an existing account document keeps its own (only `updatedAt` is bumped). An offline favourite, tag or status change is counted among the unsynced changes at sign-out, but like an offline title edit it is not exported: the pending queue carries only the URL, so if the user confirms the sign-out that change is lost (the bookmark itself is re-saved). Filtering, search, tag counts and sort run in memory over the loaded list (`BookmarkFilter`), so they cover only what the list has loaded so far.
- **UI as built.** One library screen with:
  - a header: brand, Search, a ⋮ menu ("Sync across devices" for a guest or "Sign out" when signed in, plus Newest/Oldest first) and an avatar ("Sign in" for a guest; signed in it opens a menu with the account and "Sign out", so sign-out is in both menus);
  - a section row: the section title ("Inbox" for the library), an "N items" badge ("1 item"; the number of links the current section, source chip, tag and search show) and a sort pill ("Recent" / "Oldest") that toggles newest/oldest first;
  - source filter chips: "All" plus one chip per source present among the loaded non-archived links; tapping the selected chip again returns to All;
  - bottom navigation (a rail from 840 px): **Library** (everything not archived), **Unread**, **Favorites** (not archived), **Archive** and **Tags** (every tag with its count; tapping one filters the library by it, shown as a removable "tag: …" chip);
  - cards: thumbnail, source chip, title, site line, saved time, up to three `#tag` chips plus "+N", and a row with **favourite** (star), **archive/unarchive** and **share**; the card ⋮ menu has Open link, Edit tags, Copy link, Favorite, Archive and Delete. Swipe left deletes with a "Removed" snackbar whose Undo restores the whole document (favourite and tags included);
  - a tag editor sheet (normalises `#Reading ` to `reading`, drops duplicates, refuses a tag over the length limit or a 21st tag with the limits message, suggests existing tags);
  - search in the header: every term must match the title, description, site name, URL or a tag;
  - the "Add a link" sheet, and a "Fetching details…" placeholder card while metadata loads.
  - **Deliberately not shown:** duration, read time and comment counts (no data source for them), and the description (stored and searchable, not on the card).
  - **Known limits:** filters, search, source chips, tag counts and the item badge cover only the links loaded so far (50, then more on "Load more"), not the whole account. Tapping a card opens the link and marks it read, so it leaves Unread; there is no "mark unread" except unarchiving, which returns a link to unread.
  - **Theme (indigo, from the owner's Stitch light and dark mocks; replaces the earlier terracotta/serif theme).** Material 3 indigo schemes as given in the mocks (light primary #37437a on #fbf8fd; dark primary #dee0ff on #111318), all contrast pairs tested at AA (4.5:1 body, 3:1 UI) for both themes. Sans only: Inter (bundled, OFL) for UI text, Roboto Flex for the brand, section title, card titles and sheet headings; no italics. Element colours the scheme has no role for live in `BookmarkPalette` (a theme extension): light maps every element onto scheme roles (cards surfaceContainerLow with no border and radius 16, item badge secondaryContainer, selected chip primary, card source chips full-round per source, FAB primaryFixed, snackbar inverseSurface with an inversePrimary "Undo", nav with no indicator pill); dark uses the mock's explicit colours (cards #1e1f26 with a #2e303b border and a divider above the action row, thumbnails radius 12, a 48×28 #bac3ff@20% pill behind the selected nav icon, FAB #bac3ff). Translucent dark tokens are pre-blended over the card into opaque colours. Header and navigation bar are translucent with a backdrop blur, but the body is not extended behind them, so content does not scroll under the blur. The mock's logo image could not be downloaded (its URL requires a Google sign-in), so the header keeps the round badge with a book icon. "/ Library" follows the brand only from 640 px wide.
  - The 'All' filter chip has no avatar (its check mark is the chip's painted checkmark), so rapid taps no longer trip AnimatedSwitcher's duplicate-key assertion; e2e flow q taps chips back to back.
  - End-to-end coverage (`app/integration_test/app_e2e_test.dart`, flows m–u): favourite, archive/unarchive, tags, search, source chips, guest-to-account migration of favourite/tags/status, swipe-delete Undo keeping favourite/tags, sort toggle, and a re-save keeping favourite/tags.
- **Not verified in this environment:** real Google sign-in, the iOS/macOS share sheet on a device or simulator, the web build in a browser, and the CI workflow on GitHub.
