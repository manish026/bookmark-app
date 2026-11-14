# Firebase: Firestore rules, emulator config, rules tests

Project id is `demo-bookmark` (a `demo-` project: no login, no real Firebase project touched).

Rules: `users/{uid}/bookmarks/{id}` only, owner-only, validated writes (see `firestore.rules`).
Everything else is denied. Optional `isFavorite` (bool) and `tags` (list of at most 20 strings
of 1..40 characters, no line breaks, each position checked explicitly because the rules language
has no loops) are accepted on create and update; `createdAt`, `url`, `normalizedUrl` and
`source` stay immutable.

The emulators need Java 21 or newer (Firebase CLI 15.x). The scripts in `tool/` use the
`firebase` CLI from `PATH`, else `firebase-tools@$FIREBASE_TOOLS_VERSION` (pinned in
`tool/lib/firebase_cli.sh`) through npx.

## Run the rules tests

```sh
cd firebase
npm install
firebase emulators:exec --only firestore --project demo-bookmark "npm test"
```

## Run the REST contract test (macOS only)

The Swift share-extension client builds the Firestore REST requests; this test replays
them against the Auth + Firestore emulators and the real rules. It needs `swift test`
(Apple toolchain) to generate `native/BookmarkShareCore/Tests/Fixtures/generated/rest_requests.json`,
so it only runs on macOS:

```sh
tool/rest_contract_test.sh
```

## Run the Firestore repository integration test

`app/integration_test/data_firestore_emulator_test.dart` (the `bookmarks_data` repository and
sign-out against the emulators; it lives in the app because a package has no runner) needs a
device or simulator (it is a Flutter `integration_test`). Same `DEVICE` / `EMULATOR_HOST` convention as
`tool/e2e.sh`:

```sh
DEVICE=emulator-5554 EMULATOR_HOST=10.0.2.2 tool/data_integration_test.sh
```

CI runs the REST contract test in the macOS job and this one in `e2e-android`, after the e2e flows.

## Start emulators for the app's integration tests

```sh
cd firebase
firebase emulators:start --only auth,firestore --project demo-bookmark
```

Ports: Auth `localhost:9099`, Firestore `localhost:8080`. UI is disabled.

To run a test command against the emulators and shut them down afterwards:

```sh
cd firebase
firebase emulators:exec --only auth,firestore --project demo-bookmark "<your test command>"
```

In the app, point at the emulators with `useAuthEmulator('localhost', 9099)` and
`useFirestoreEmulator('localhost', 8080)` (use `10.0.2.2` from the Android emulator).
