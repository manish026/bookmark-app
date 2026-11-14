# Firebase: Firestore rules, emulator config, rules tests

Project id is `demo-bookmark` (a `demo-` project: no login, no real Firebase project touched).

Rules: `users/{uid}/bookmarks/{id}` only, owner-only, validated writes (see `firestore.rules`).
Everything else is denied.

## Run the rules tests

```sh
cd firebase
npm install
firebase emulators:exec --only firestore --project demo-bookmark "npm test"
```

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
