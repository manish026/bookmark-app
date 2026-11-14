# Bookmarks app

The Flutter app shell: platform runners, dependency wiring, routing and theme.
It is the only package that imports the concrete `auth`, `bookmarks_data` and
`metadata` implementations; everything else depends on domain interfaces.

```
lib/
  main.dart                 calls bootstrapApp() and runs it
  bootstrap.dart            Firebase init, emulators, wiring -> AppDependencies
  app.dart                  BookmarkApp: theme, session host, share + resume
  firebase_options.dart     FirebaseOptions from --dart-define (replaceable)
  config/app_config.dart    other --dart-define values
  dev/                      EmulatorGoogleSignInGateway (USE_EMULATOR only)
  di/app_dependencies.dart  the injectable dependency set (+ web rules)
  di/session_host.dart      guest / per-uid ProviderScopes (design 6.3, 6.10)
  di/guest_migrator.dart    guest store -> account upload on sign-in
  share/                    ShareIntake, ShareRouter, ShareCoordinator
```

## How it fits together

- `bootstrap()` initialises Firebase, calls `configureSharedKeychain` when
  `KEYCHAIN_GROUP` is set (before anything else touches Auth), points Auth and
  Firestore at the emulators when `USE_EMULATOR=true`, applies
  `FirestoreBootstrap.configure`, and returns `AppDependencies`. If any step
  throws, `bootstrapApp()` shows a "Bookmarks could not start" screen instead.
- `BookmarkApp(deps: ...)` takes everything from `AppDependencies`, so tests
  and e2e runs pass fakes.
- Guest first (design 6.10): there is no sign-in gate. The splash shows only
  while the auth session is being restored; then the bookmark list opens,
  either in guest mode or in the signed-in account. Sign-in is optional and
  offered by a soft prompt after the first save has its details (bottom sheet
  on narrow screens, banner on wide ones; "Not now" is remembered) and by
  "Sync across devices" in the overflow menu.
- `SessionHost` wraps the navigator in one `ProviderScope` per session:
  - Guest: `LocalBookmarkRepository` (SharedPreferences; browser storage on
    web), one instance for the app's lifetime. Guests never touch Firestore;
    the Firestore repository factory is only ever called for a signed-in uid.
  - Signed in: `FirestoreBookmarkRepository` for that uid, built lazily inside
    the scope and disposed with it.
  Each scope serves exactly one session; a session change shows the splash
  for one frame so nothing (including the navigator) is carried over.
- Guest to account: every signed-in session start runs `MigrateGuestBookmarks`
  when the guest store is not empty. Links are upserted with their ids and
  `createdAt`, and the guest store is cleared only after Firestore confirmed
  the writes while the same user is still signed in. Success shows "Added N
  saved links to your account"; a failure keeps the guest data quietly and is
  retried at the next session start. Runs never overlap.
- Sign-out runs the safe flow (flush, warn about unsynced items), clears the
  Firestore cache, and returns to the guest list. Synced links stay in the
  account; they are not copied to the device.
- Shares (design 6.4): `ShareRouter` feeds the initial share and later shares
  (deduplicated within 2 s) to `ShareCoordinator`, which saves them through
  the current session (guest store or account) and says "Saved to
  Bookmarks". A share that arrives before the session is restored is queued
  and saved when the first session starts. On every session start and app
  resume the queue is flushed for that session (the iOS/macOS
  share-extension inbox is drained first); entries tagged to another account
  are never flushed. After sign-in, entries left over from guest mode are
  saved into the new account.
- Web: no share intake, no metadata fetching and no background enrichment.
  Web saves (guest or signed in) stay `pending` so a native client enriches
  them later.

## Running

Prerequisites: Flutter 3.50+, and the Firebase CLI for the emulators.

### Against the local emulators (no Firebase project needed)

```sh
cd firebase && firebase emulators:start --project demo-bookmark
# in another terminal
cd app
flutter run -d chrome  --dart-define=USE_EMULATOR=true
flutter run -d macos   --dart-define=USE_EMULATOR=true
flutter run -d ios     --dart-define=USE_EMULATOR=true    # simulator
flutter run -d android --dart-define=USE_EMULATOR=true \
  --dart-define=EMULATOR_HOST=10.0.2.2                    # Android emulator
```

The default Firebase options target the `demo-bookmark` project, which the
emulators accept without credentials.

Sign-in against the emulators: with `USE_EMULATOR=true`, `bootstrap()` wires
`EmulatorGoogleSignInGateway` (`lib/dev/`) instead of the real Google SDK.
"Continue with Google" then signs in through the unchanged production path
(`signInWithCredential`) with an unsigned emulator ID token for
`dev@bookmark.test`, so it works on every platform without OAuth clients and
always maps to the same emulator uid. A real backend rejects that token, and
it is never used without `USE_EMULATOR=true`. Real Google sign-in needs OAuth
clients (see the checklist below).

Guest mode works without any of this: the app is fully usable before sign-in,
and Firebase is only initialised, not used, until the user signs in.

### Against a real Firebase project

Pass the options as dart-defines (or use a file:
`flutter run --dart-define-from-file=firebase.env.json`):

```sh
flutter run -d android \
  --dart-define=FIREBASE_API_KEY=... \
  --dart-define=FIREBASE_APP_ID=1:1234:android:abcd \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=1234 \
  --dart-define=FIREBASE_PROJECT_ID=my-project \
  --dart-define=GOOGLE_SERVER_CLIENT_ID=WEB_CLIENT_ID.apps.googleusercontent.com
```

`FIREBASE_APP_ID` differs per platform (android/ios/web app registrations), so
use one define file per platform.

### Tests

```sh
cd app
dart analyze
flutter test
```

Tests use fakes from `package:core/testing.dart` and
`package:bookmarks_domain/testing.dart`; they never reach the network or a
real Firebase.

End-to-end flows (`integration_test/`) run the real app composition against
the Auth and Firestore emulators (ports 9099/8080 from `firebase/firebase.json`)
on a device or simulator:

```sh
DEVICE=<flutter device id> tool/e2e.sh                      # iOS sim, macOS
DEVICE=emulator-5554 EMULATOR_HOST=10.0.2.2 tool/e2e.sh     # Android emulator
```

They cover the guest first run, guest add/share with the soft prompt, guest
never writing Firestore, the guest-to-account upload, a second device's
extension write, dedupe, delete/undo, account switching with unsynced items,
sign-out/sign-in in one session, and the security rules.

## dart-define reference

| Name | Default | Purpose |
|---|---|---|
| `FIREBASE_API_KEY` | `AIzaSyDemoKeyDemoKeyDemoKeyDemoKey00000` | Firebase API key. The default is fake but well-formed (the iOS/macOS SDK aborts on a malformed key); the emulators accept any key |
| `FIREBASE_APP_ID` | `1:<sender>:<platform>:0000000000000000` | Firebase app id for this platform |
| `FIREBASE_MESSAGING_SENDER_ID` | `000000000000` | Sender id (project number) |
| `FIREBASE_PROJECT_ID` | `demo-bookmark` | Project id; `demo-*` ids are emulator-only |
| `FIREBASE_AUTH_DOMAIN` | `<project>.firebaseapp.com` | Web only |
| `FIREBASE_STORAGE_BUCKET` | `<project>.appspot.com` | Storage bucket |
| `FIREBASE_IOS_BUNDLE_ID` | `dev.bookmarkinbox.app` | iOS/macOS only |
| `USE_EMULATOR` | `false` | Use the Auth and Firestore emulators and the dev emulator Google sign-in (`EmulatorGoogleSignInGateway`) |
| `EMULATOR_HOST` | `localhost` | Emulator host; `10.0.2.2` from the Android emulator |
| `AUTH_EMULATOR_PORT` | `9099` | Must match `firebase/firebase.json` |
| `FIRESTORE_EMULATOR_PORT` | `8080` | Must match `firebase/firebase.json` |
| `GOOGLE_CLIENT_ID` | unset | iOS/macOS OAuth client id, if not in `GoogleService-Info.plist` |
| `GOOGLE_SERVER_CLIENT_ID` | unset | Web OAuth client id; **required on Android** |
| `KEYCHAIN_GROUP` | unset | iOS/macOS keychain access group shared with the share extension, e.g. `<TEAMID>.dev.bookmarkinbox.app.shared` |

## Replacing firebase_options.dart with flutterfire output

`lib/firebase_options.dart` is deliberately replaceable:

1. `dart pub global activate flutterfire_cli`
2. `cd app && flutterfire configure --project=<your-project> --out=lib/firebase_options.dart`
3. flutterfire generates `DefaultFirebaseOptions.currentPlatform`. In
   `lib/bootstrap.dart`, change `AppFirebaseOptions.current` to
   `DefaultFirebaseOptions.currentPlatform` (one line), and delete
   `test/config_test.dart`'s Firebase-options test, which covers the
   dart-define version only.
4. Commit or ignore the generated file according to your secrets policy.
   (Firebase client config is not secret, but keep projects separate per
   environment.)

## Per-platform setup checklist

Details for every step are in [`packages/auth/README.md`](../packages/auth/README.md).

**All platforms**
- [ ] Firebase project created; Google provider enabled in Authentication.
- [ ] Firestore created; deploy `firebase/firestore.rules` and indexes.

**Android**
- [ ] App registered with package name `dev.bookmarkinbox.app`.
- [ ] SHA-1 and SHA-256 of every signing key added; `google-services.json`
      re-downloaded if you use it.
- [ ] `GOOGLE_SERVER_CLIENT_ID` (web client id) passed at build time.
- [ ] Share: `ACTION_SEND text/plain` is handled by `MainActivity`; test by
      sharing a link from Chrome or YouTube.

**iOS**
- [ ] App registered; `GoogleService-Info.plist` in the Runner target.
- [ ] `REVERSED_CLIENT_ID` URL scheme in `ios/Runner/Info.plist`.
- [ ] Keychain Sharing on Runner and ShareExtension with the same group; pass
      `KEYCHAIN_GROUP=<TEAMID>.<group>`.
- [ ] App Group shared by Runner and ShareExtension (native inbox).
- [ ] Share extension setup: `app/ios/SHARE_EXTENSION.md` (when present) and
      `app/ios/ShareExtension/README_GoogleService-Info.md`.

**macOS**
- [ ] Same Firebase registration and `GoogleService-Info.plist` as iOS.
- [ ] `com.apple.security.network.client` and `keychain-access-groups` in both
      `DebugProfile.entitlements` and `Release.entitlements`.
- [ ] Pass `KEYCHAIN_GROUP` as on iOS.

**Web**
- [ ] Replace the `google-signin-client_id` placeholder in `web/index.html`
      with the web OAuth client id.
- [ ] Add your origins (including `http://localhost:<port>`) to the OAuth
      client and the domain to Firebase authorised domains.
- [ ] Sign-in uses a popup; it must start from a user tap.
