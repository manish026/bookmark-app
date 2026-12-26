# Bookmarks: owner setup guide

From "works against local emulators" to "running for real on your devices".
Every id, path and define below is copied from the repo. Placeholders are in
`<ANGLE_BRACKETS>`. Each step is tagged **[you]** (needs your accounts or your
hands) or **[repo]** (already done, listed so you know it exists).

## 0. Status: verified vs not

Verified in the repo (against emulators and unsigned builds): unit tests,
Firestore rules tests, the REST contract test, the Android emulator e2e flows,
`flutter build ios --simulator --no-codesign`, `flutter build macos`, and the
Swift package tests. Sign-in in those runs is the **emulator-only fake Google
token**.

**NOT verified** (design doc section 10, "Not verified in this environment"):

- Real Google sign-in on any platform.
- The iOS/macOS share sheet on a device or simulator. No extension has been run.
- The web build in a browser.
- The CI workflow on GitHub.

Treat everything in sections 2 to 4 as a first attempt. Expect to debug the
Apple keychain-sharing path in particular (design doc section 9 flags it as the
riskiest piece). If a step below fails, that is new information, not a mistake
in the guide.

Defaults worth knowing: with no `FIREBASE_*` defines the app targets the
emulator project `demo-bookmark`. Guest mode works with no Firebase project at
all; Firebase is only initialised, not used, until you sign in.

## 1. Firebase project

1. **[you]** Create a project at <https://console.firebase.google.com>. Note
   the **project id** (`<PROJECT_ID>`) and, under Project settings > General,
   the **project number** (this is `FIREBASE_MESSAGING_SENDER_ID`).
2. **[you]** Authentication > Get started > Sign-in method > enable **Google**.
   This also auto-creates a "Web client (auto created by Google Service)"
   OAuth client. Its client id is your **web client id** (`<WEB_CLIENT_ID>`),
   used as `GOOGLE_SERVER_CLIENT_ID`. Find it under Authentication > Sign-in
   method > Google > Web SDK configuration, or in Google Cloud Console >
   APIs & Services > Credentials.
3. **[you]** Firestore Database > Create database > **production mode**.
   Pick a region. **The region is permanent** and cannot be changed later;
   choose one near you and your users.
4. **[you]** Register the apps (Project settings > Your apps) with exactly
   these ids:

   | Platform | Register as | Value |
   |---|---|---|
   | Android | package name | `dev.bookmarkinbox.app` |
   | Apple (iOS **and** macOS) | bundle id | `dev.bookmarkinbox.app` |
   | Web | nickname | anything |

   iOS and macOS share one Apple registration and one `GoogleService-Info.plist`
   (`app/README.md`: macOS is "same Firebase registration as iOS"; the macOS
   bundle id is also `dev.bookmarkinbox.app`). The share extension's bundle id
   is `dev.bookmarkinbox.app.ShareExtension`; it is not registered separately.
5. **[you]** Download the config files you need. All of these are gitignored
   (root `.gitignore`: `GoogleService-Info.plist`, `google-services.json`,
   `**/firebase_options_local.dart`):

   | File | Where it goes | Needed? |
   |---|---|---|
   | `GoogleService-Info.plist` | Xcode: added to **both** `Runner` and `ShareExtension` targets, for iOS and again for macOS (section 3) | Yes for Apple. The extension reads it from its own bundle |
   | `google-services.json` | Nowhere. The Android Gradle build does **not** apply the `google-services` plugin (`app/android/app/build.gradle.kts`) | Only to read values: `client_type: 3` is the web client id |

6. **[you]** Choose how the app gets its Firebase options. Pick **one**.

   **Option A (recommended): `--dart-define` values.** No code change. Create
   one file per platform (the app id differs per platform), for example
   `app/firebase.android.json`:

   ```json
   {
     "FIREBASE_API_KEY": "<API_KEY>",
     "FIREBASE_APP_ID": "<APP_ID_FOR_THIS_PLATFORM>",
     "FIREBASE_MESSAGING_SENDER_ID": "<PROJECT_NUMBER>",
     "FIREBASE_PROJECT_ID": "<PROJECT_ID>",
     "GOOGLE_SERVER_CLIENT_ID": "<WEB_CLIENT_ID>.apps.googleusercontent.com"
   }
   ```

   Run with `flutter run --dart-define-from-file=firebase.android.json`.
   `firebase.env.json` or similar is **not** gitignored. Firebase client config
   is not secret, but add your define files to `.gitignore` to keep projects
   separate. Optional defines: `FIREBASE_AUTH_DOMAIN` (web, defaults to
   `<project>.firebaseapp.com`), `FIREBASE_STORAGE_BUCKET`,
   `FIREBASE_IOS_BUNDLE_ID` (defaults to `dev.bookmarkinbox.app`).

   **Option B: `flutterfire configure`.**

   ```sh
   dart pub global activate flutterfire_cli
   cd app && flutterfire configure --project=<PROJECT_ID> --out=lib/firebase_options.dart
   ```

   This overwrites `lib/firebase_options.dart` with `DefaultFirebaseOptions`.
   Then, per `app/README.md`: in `lib/bootstrap.dart` change
   `AppFirebaseOptions.current` to `DefaultFirebaseOptions.currentPlatform`
   (one line), and delete the Firebase-options test in `test/config_test.dart`.
   Caveat: the emulator e2e scripts and CI rely on the `demo-bookmark` defaults
   of the dart-define version, so Option B changes what they target. Prefer A.

7. **[you]** Deploy rules and indexes (`firebase/firebase.json` points at
   `firestore.rules` and `firestore.indexes.json`; the indexes file is empty):

   ```sh
   cd firebase
   firebase login
   firebase use <PROJECT_ID>
   firebase deploy --only firestore:rules,firestore:indexes
   ```

   The rules allow only `users/{uid}/bookmarks/{id}`, owner-only, with
   validated fields. Everything else is denied. [repo]: rules and tests exist.

## 2. Google sign-in per platform

All of this is **unverified** end to end. Details: `packages/auth/README.md`.

### Android

1. **[you]** Get the debug SHA-1 and SHA-256:

   ```sh
   keytool -list -v -keystore ~/.android/debug.keystore \
     -alias androiddebugkey -storepass android -keypass android
   ```

   (`./gradlew signingReport` in `app/android` also works once Flutter has
   generated `gradlew`, which is gitignored.)
2. **[you]** Firebase console > Project settings > your Android app > Add
   fingerprint: add SHA-1 **and** SHA-256 for debug, for your release key
   (section 5) and, once on Play, the Play App Signing key.
3. **[you]** Pass `GOOGLE_SERVER_CLIENT_ID=<WEB_CLIENT_ID>.apps.googleusercontent.com`
   on every build. It is **required** on Android (Credential Manager).
4. **[you]** Add the `INTERNET` permission to
   `app/android/app/src/main/AndroidManifest.xml`. Only the debug and profile
   manifests declare it today, so a **release build has no network access**
   (found while writing this guide; untested):

   ```xml
   <uses-permission android:name="android.permission.INTERNET"/>
   ```

### iOS and macOS

1. **[you]** Add the URL scheme to `app/ios/Runner/Info.plist` **and**
   `app/macos/Runner/Info.plist`. Neither file has a `CFBundleURLTypes` entry
   yet. Use the `REVERSED_CLIENT_ID` value from `GoogleService-Info.plist`:

   ```xml
   <key>CFBundleURLTypes</key>
   <array><dict>
     <key>CFBundleURLSchemes</key>
     <array><string>com.googleusercontent.apps.XXXX-YYYY</string></array>
   </dict></array>
   ```
2. **[you]** The iOS client id comes from `CLIENT_ID` in the plist. If it is
   not picked up, pass `--dart-define=GOOGLE_CLIENT_ID=<IOS_CLIENT_ID>`.
3. Keychain sharing and the keychain group define: section 3.

### Web

1. **[you]** In `app/web/index.html`, replace the placeholder in
   `<meta name="google-signin-client_id" content="WEB_CLIENT_ID.apps.googleusercontent.com">`
   with your web client id.
2. **[you]** Google Cloud Console > Credentials > the web OAuth client >
   Authorised JavaScript origins: add `http://localhost:<port>` (use a fixed
   `--web-port`) and your hosting domain.
3. **[you]** Firebase console > Authentication > Settings > Authorised domains:
   add your hosting domain (`localhost` is there by default).
4. Sign-in uses a popup, so it must start from a user tap.

## 3. Apple side (iOS and macOS)

Requires a paid Apple Developer account (needed for keychain sharing and App
Groups on device) and Xcode.

1. **[you]** Enrol in the Apple Developer Program. Find your **Team ID**
   (`<TEAMID>`, 10 characters) at developer.apple.com > Membership.
2. **[repo]** Identifiers already in the code:

   | Item | Value |
   |---|---|
   | App bundle id (iOS and macOS) | `dev.bookmarkinbox.app` |
   | Extension bundle id | `dev.bookmarkinbox.app.ShareExtension` |
   | App Group | `group.dev.bookmarkinbox.app` |
   | Keychain group in entitlements | `$(AppIdentifierPrefix)dev.bookmarkinbox.app.shared` |
   | Info.plist key the extension reads | `BookmarkKeychainAccessGroup` |
   | iOS deployment target | 15.0 |

3. **[you]** Open `app/ios/Runner.xcworkspace` in Xcode. Under Signing &
   Capabilities select your team for **both** `Runner` and `ShareExtension`,
   in all configurations. Signing is already Automatic and
   `DEVELOPMENT_TEAM` is empty until you do this.
4. **[you]** Check both targets show the App Group `group.dev.bookmarkinbox.app`
   ticked (Automatic signing registers it) and the Keychain Sharing group.
5. **[you]** Repeat steps 3 and 4 in `app/macos/Runner.xcworkspace`. On macOS
   a `group.`-prefixed App Group needs a provisioning profile containing it;
   Automatic signing registers it on macOS 15 and later. On older macOS the
   fallback is `<TEAMID>.dev.bookmarkinbox.app`, which means editing the
   entitlements **and** `ShareConstants.appGroup` in `native/BookmarkShareCore`
   together.
6. **[you]** Add `GoogleService-Info.plist` to **both** targets (`Runner` and
   `ShareExtension`), on iOS and again on macOS. Drag it into Xcode and tick
   both targets. Without it in the extension, every share is queued in the App
   Group inbox and imported on next launch (it still works, just not direct
   writes). See `ShareExtension/README_GoogleService-Info.md` in each platform.
7. **[you]** The keychain group string passed to the app:

   ```
   KEYCHAIN_GROUP=<TEAMID>.dev.bookmarkinbox.app.shared
   ```

   Example from the repo docs: `ABCDE12345.dev.bookmarkinbox.app.shared`. It
   must equal what the extension resolves from `BookmarkKeychainAccessGroup`.
   If they differ, the extension sees no user and every share is queued.
   Add this define to your Apple define files (section 1, Option A) or pass it
   directly.
8. **macOS entitlements: NoTeam vs full.** [repo] Xcode refuses to build a
   macOS target with `keychain-access-groups` or `application-groups` unless a
   team is set. `CODE_SIGN_ENTITLEMENTS` is therefore
   `...$(BOOKMARK_NO_TEAM_SUFFIX_$(DEVELOPMENT_TEAM)).entitlements`:

   | State | File used | Contains |
   |---|---|---|
   | `DEVELOPMENT_TEAM` empty | `*-NoTeam.entitlements` | sandbox + network client only |
   | Team selected | `DebugProfile.entitlements`, `Release.entitlements`, `ShareExtension.entitlements` | plus App Group and keychain group |

   **[you]** The swap is automatic: select a team and the full files are used.
   Do not edit anything. With NoTeam files, macOS sign-in fails (keychain error
   `-34018`) and macOS shares report "Couldn't save this link".
9. **[you]** If you restrict the iOS API key by bundle id in Google Cloud
   Console > Credentials, allow **both** `dev.bookmarkinbox.app` and
   `dev.bookmarkinbox.app.ShareExtension` (the extension calls Secure Token
   with the second one). Android keys restrict by package name plus SHA-1.
   Leaving the keys unrestricted is acceptable for the first run.
10. **[you]** If you upgrade FlutterFire later: the extension pins
    `firebase-ios-sdk` to exactly **13.1.1** (`FIREBASE_SDK_VERSION` in
    `native/tools/add_share_extension.rb`). Keep it equal to FlutterFire's pin.

## 4. Run each platform for real

Run from `app/`. `--dart-define-from-file` files come from section 1.
Find device ids with `flutter devices`.

```sh
# Android device
flutter run -d <DEVICE_ID> --dart-define-from-file=firebase.android.json

# iOS device (after section 3)
flutter run -d <DEVICE_ID> --dart-define-from-file=firebase.ios.json \
  --dart-define=KEYCHAIN_GROUP=<TEAMID>.dev.bookmarkinbox.app.shared

# macOS (after section 3)
flutter run -d macos --dart-define-from-file=firebase.ios.json \
  --dart-define=KEYCHAIN_GROUP=<TEAMID>.dev.bookmarkinbox.app.shared

# Web (fixed port so the OAuth origin matches)
flutter run -d chrome --web-port=<PORT> --dart-define-from-file=firebase.web.json
```

Do **not** pass `USE_EMULATOR=true` for real runs: it swaps in the fake Google
sign-in gateway and points at the emulators.

If startup fails you get a "Bookmarks could not start" screen with the error.
A wrong keychain group does not stop startup; it logs
`Shared keychain "..." could not be configured` and continues without a shared
session.

### Test the share sheet (unverified; first real run)

1. Run the app on the device as above. Stay **signed out** (guest).
2. Share a link from Safari (iOS/macOS) or Chrome/YouTube (Android).
   - iOS: first use, enable **Bookmark Inbox** under "More" in the share sheet.
   - macOS: run the app once, then System Settings > General > Login Items &
     Extensions > Sharing > tick "Bookmark Inbox".
   - Expected: "Saved" (guest saves read the same as synced ones; Android says
     "Saved to Bookmarks" inside the app).
3. Open the app. The link should be in the list (imported from the inbox on
   launch or foreground on Apple platforms).
4. Tap "Sync across devices" in the overflow menu (or accept the soft prompt)
   and sign in with Google. Expect "Added N saved links to your account".
5. Share another link. On Apple platforms the extension now writes straight to
   Firestore using the session from the shared keychain.
6. Open the app on a second signed-in device (same Google account). The
   links appear, new ones with `metadataStatus: pending` until a native client
   enriches them.
7. Offline check: turn on Airplane Mode and share. Expected on Apple:
   "Saved, will sync"; the app imports it next launch.
8. If step 5 queues instead of writing, suspect the keychain group (step 7 in
   section 3), the missing plist in the extension target, or the team not set.

## 5. Release checklist

1. **Bundle id. [you]** `dev.bookmarkinbox.app` is a **placeholder**. It is the
   Android `applicationId`/`namespace`, the iOS/macOS bundle id, and appears in
   the App Group, keychain group, extension bundle id, Swift
   `ShareConstants`, Firebase registrations and OAuth clients. It is hard to
   change after release. Decide now; if you change it, do it before step 1 of
   section 1 so you register the final id once.
2. **Sign in with Apple. [you]** Design doc section 9: shipping the iOS app to
   the App Store with Google sign-in may require also offering Sign in with
   Apple (App Review guideline). Not implemented. Decide before submitting.
3. **Privacy policy and store forms. [you]** The app stores saved URLs, page
   titles/descriptions/thumbnail URLs it fetches, and Google account basics
   from sign-in (uid, and what Firebase Auth keeps such as email and name).
   Guest bookmarks stay on the device. Use this for the privacy policy, the
   Play Data safety form and the App Store privacy labels. Host the policy at a
   public URL.
4. **Android release signing. [you]** `build.gradle.kts` currently signs
   release with the **debug** key (there is a TODO). Create a keystore, keep it
   out of git (`key.properties`, `*.jks`, `*.keystore` are gitignored), and
   wire a `release` signing config:

   ```sh
   keytool -genkey -v -keystore ~/upload-keystore.jks -keyalg RSA \
     -keysize 2048 -validity 10000 -alias upload
   ```

   Add the release SHA-1/SHA-256 to Firebase (section 2), then
   `flutter build appbundle --dart-define-from-file=firebase.android.json`.
   Also add the INTERNET permission (section 2). Untested.
5. **Web hosting. [you]** `firebase/firebase.json` has no hosting section yet.
   Add one (untested sketch):

   ```json
   "hosting": { "public": "../app/build/web",
     "ignore": ["firebase.json", "**/.*", "**/node_modules/**"] }
   ```

   For a single-page app you may also need a rewrite to `/index.html`. Then:

   ```sh
   cd app && flutter build web --release --dart-define-from-file=firebase.web.json
   cd ../firebase && firebase deploy --only hosting
   ```

   Add the hosting domain to the authorised origins and domains (section 2).
   Web does no metadata fetching; saves stay `pending`.
6. **iOS/macOS distribution. [you]** App Store Connect record, archive in
   Xcode with your team. Whether macOS ships via the App Store or directly is
   an open decision (design doc section 8; it only affects sandbox entitlements).

## 6. Run the verification yourself

All from the repo root unless noted. `DEVICE` ids come from `flutter devices`.

| Command | What it does | Needs |
|---|---|---|
| `tool/check.sh` | `flutter pub get`, `dart format` check, `flutter analyze --fatal-infos --fatal-warnings`, then unit tests for `app` and every package | Flutter |
| `tool/rules_test.sh` | Firestore rules tests on the emulator (`npm ci`, then `emulators:exec` + `npm test`) | Node 20, Java 21 |
| `tool/swift_test.sh` | `swift test` in `native/BookmarkShareCore` | macOS, Swift toolchain |
| `tool/rest_contract_test.sh` | Swift REST client requests replayed against the Auth + Firestore emulators and real rules | macOS only, Node, Java 21 |
| `DEVICE=<id> tool/e2e.sh` | App e2e flows against the emulators (`USE_EMULATOR=true`) | A device or simulator, Node, Java 21 |
| `DEVICE=emulator-5554 EMULATOR_HOST=10.0.2.2 tool/e2e.sh` | Same on the Android emulator | Android emulator |
| `DEVICE=<id> tool/data_integration_test.sh` | Firestore repository integration test against the emulators | Same as e2e |
| `tool/android_unit_test.sh` | `./gradlew :app:testDebugUnitTest` in `app/android` | Java 17, Android SDK |

The scripts use the `firebase` CLI from `PATH`, else `npx --yes firebase-tools@<pinned version>` (the pinned version, currently 15.36.0, lives in `tool/lib/firebase_cli.sh`). The emulators need **Java 21 or newer** (the current Firebase CLI refuses older versions); the Android Gradle unit-test script still uses Java 17.
All of these use the emulator project `demo-bookmark`; none touch your real
project. CI (`.github/workflows/ci.yaml`) runs the same scripts plus
`flutter build web --release` and unsigned iOS/macOS builds. It has **not**
been observed running on GitHub.

## 7. Known limitations and next steps

From design doc section 10 and the code:

- **Unverified:** real Google sign-in, share sheet on device, web in a browser,
  CI on GitHub (section 0).
- **Device-clock timestamps.** The Dart client writes device-clock
  `createdAt`/`updatedAt`; the Swift extension uses server timestamps. Order
  across devices can drift with clock skew. Accepted for v1.
- **Web guest mode is multi-tab fragile.** Guest data is browser storage. Each
  operation reloads state first, so sequential saves from different tabs merge,
  but there is no cross-tab lock; two tabs writing within microseconds can
  still race (`packages/bookmarks_data/LOCAL_STORE.md`). Web runs Firestore
  without offline persistence.
- **Web is limited.** No share intake, no metadata fetching, no background
  enrichment. Saves stay `pending` until a native client enriches them.
- **Metadata coverage** on Instagram and X will be poor on-device (often only
  partial). The fix, a Cloud Function fallback, is deferred (needs Blaze plan
  and a server). Unsupported sites fall back to the host name.
- **No resurfacing, reminders, search or push notifications.** Nothing built.
- **Re-sharing an existing link** leaves the document untouched (`updatedAt` is
  not bumped).
- **macOS needs a team** for sign-in and shares (section 3, step 8).
- **Not in the repo yet:** Sign in with Apple, Android release signing, the
  Android `INTERNET` permission in the main manifest, Firebase Hosting config,
  a privacy policy.
- **Ongoing:** keep Dart and Swift URL normalisers in step through the shared
  fixture `packages/core/test/fixtures/url_normalization.json`; keep the
  extension's `firebase-ios-sdk` pin equal to FlutterFire's.
