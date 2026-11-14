# auth

`FirebaseAuthRepository` implements `core`'s `AuthRepository` with
`firebase_auth` 7.x and `google_sign_in` 7.x. Firebase and Google are behind
`FirebaseAuthGateway` / `GoogleSignInGateway`, so the repository is unit-tested
with fakes and no Firebase initialisation.

```dart
await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
await configureSharedKeychain('TEAMID.group.com.example.bookmark'); // iOS/macOS only
final auth = FirebaseAuthRepository(
  google: DefaultGoogleSignInGateway(
    // serverClientId: the *web* OAuth client id (required on Android).
    // clientId: iOS/macOS client id if not read from GoogleService-Info.plist.
    serverClientId: 'WEB_CLIENT_ID.apps.googleusercontent.com',
  ),
);
```

Failures: user abort is `Cancelled`; `network-request-failed` is `Offline`;
everything else is `Unknown(message)`. Nothing is thrown.

## Platform setup (done by the app builder)

Enable the Google provider in Firebase Console > Authentication > Sign-in
method first. Then create the OAuth clients in Google Cloud Console (same
project) or let `flutterfire configure` / the Firebase config files create them.

### Android
1. Add the app in Firebase with its package name.
2. Add the SHA-1 **and** SHA-256 fingerprints of every signing key (debug,
   release, Play App Signing key): `./gradlew signingReport`.
3. Re-download `google-services.json` after adding fingerprints.
4. Pass the **web** client id as `serverClientId` (Credential Manager requires
   it). It is the `client_type: 3` entry in `google-services.json`.

### iOS
1. Add the app in Firebase with its bundle id; add `GoogleService-Info.plist`
   to the Runner target.
2. In `ios/Runner/Info.plist` add a URL type whose scheme is the
   `REVERSED_CLIENT_ID` value from `GoogleService-Info.plist`:
   ```xml
   <key>CFBundleURLTypes</key>
   <array><dict>
     <key>CFBundleURLSchemes</key>
     <array><string>com.googleusercontent.apps.XXXX-YYYY</string></array>
   </dict></array>
   ```
3. Provide `CLIENT_ID` via the plist or `DefaultGoogleSignInGateway(clientId:)`.
   Also set `GIDServerClientID` (web client id) in `Info.plist` if you need a
   server client id.
4. Keychain sharing (Share Extension): enable the **Keychain Sharing**
   capability on the Runner and the extension target with the same group, e.g.
   `com.example.bookmark`. The access group passed to
   `configureSharedKeychain` is `<TeamID>.<that group>`. Requires a paid
   Apple Developer team to run on device.

### macOS
1. Same Firebase app registration and `GoogleService-Info.plist`
   (add to the Runner target) and the same `CFBundleURLTypes` entry in
   `macos/Runner/Info.plist`.
2. Entitlements (`DebugProfile.entitlements` **and** `Release.entitlements`):
   - `com.apple.security.network.client` = true
   - `keychain-access-groups` = `$(AppIdentifierPrefix)com.example.bookmark`
     (keychain sharing; the same group as the extension).
3. Without the keychain-sharing entitlement, sign-in fails with a keychain
   error (`-34018`).

### Web
Add the web OAuth client id as a meta tag in `web/index.html` `<head>`:
```html
<meta name="google-signin-client_id" content="WEB_CLIENT_ID.apps.googleusercontent.com">
```
Add the app's origins (including `http://localhost:<port>` for dev) to the
OAuth client's Authorised JavaScript origins, and add the domain to Firebase
Console > Authentication > Settings > Authorised domains.

On web (`kIsWeb`, overridable via `FirebaseAuthRepository(isWeb:)`) sign-in
uses `FirebaseAuth.signInWithPopup(GoogleAuthProvider())` because
`google_sign_in` 7.x cannot `authenticate()` on web. `popup-closed-by-user` and
`cancelled-popup-request` map to `Cancelled`; `signOut` signs out of Firebase
only. Sign-in must be triggered from a user gesture or the browser blocks the
popup (`popup-blocked` maps to `Unknown`).

## Tests

`flutter test` from this directory.
