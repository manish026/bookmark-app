# Bookmarks app

The Flutter app shell: platform runners, dependency wiring, routing and theme.
It is the only package that imports the concrete `auth`, `bookmarks_data` and
`metadata` implementations; everything else depends on domain interfaces.

```
lib/
  main.dart                 calls bootstrapApp() and runs it
  bootstrap.dart            Firebase init, emulators, wiring -> AppDependencies
  app.dart                  BookmarkApp: router, theme, share + resume handling
  firebase_options.dart     FirebaseOptions from --dart-define (replaceable)
  config/app_config.dart    other --dart-define values
  di/app_dependencies.dart  the injectable dependency set (+ web rules)
  di/signed_in_scope.dart   per-uid ProviderScope (design 6.3)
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
- Routes: `/splash` while auth is unknown, `/sign-in` when signed out, `/`
  (bookmark list) when signed in. The router refreshes on every auth change.
- `SignedInScope` creates a nested `ProviderScope`, keyed by uid, only while
  signed in. The Firestore repository is created lazily inside it, so nothing
  touches Firestore before sign-in, and signing out disposes it.
- Shares (design 6.4): `ShareRouter` feeds the initial share and later shares
  (deduplicated within 2 s) to `ShareCoordinator`. Signed in, a share is saved
  at once. Signed out, it is queued locally and the sign-in screen shows
  "Sign in to save your link". On sign-in and on every app resume the queue is
  flushed (the iOS/macOS share-extension inbox is drained first). Entries
  tagged to another account are never flushed.
- Web: no share intake, no metadata fetching and no background enrichment. Web
  saves stay `pending` so a native client enriches them later.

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
emulators accept without credentials. Real Google sign-in still needs OAuth
clients (see the checklist below). The Auth emulator's fake Google flow works
on web.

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

## dart-define reference

| Name | Default | Purpose |
|---|---|---|
| `FIREBASE_API_KEY` | `demo-api-key` | Firebase API key |
| `FIREBASE_APP_ID` | `1:<sender>:<platform>:0000000000000000` | Firebase app id for this platform |
| `FIREBASE_MESSAGING_SENDER_ID` | `000000000000` | Sender id (project number) |
| `FIREBASE_PROJECT_ID` | `demo-bookmark` | Project id; `demo-*` ids are emulator-only |
| `FIREBASE_AUTH_DOMAIN` | `<project>.firebaseapp.com` | Web only |
| `FIREBASE_STORAGE_BUCKET` | `<project>.appspot.com` | Storage bucket |
| `FIREBASE_IOS_BUNDLE_ID` | `dev.bookmarkinbox.app` | iOS/macOS only |
| `USE_EMULATOR` | `false` | Use the Auth and Firestore emulators |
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
