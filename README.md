# Bookmark

A cross-platform bookmark app (Android, iOS, macOS, web) built with Flutter. Users save links from anywhere through the system share sheet or an Add button; bookmarks are stored per user in Firestore, enriched with page metadata (Open Graph, YouTube oEmbed), and shown in a live list. Sign-in is with Google through Firebase Auth.

## Architecture

```
            app/                      composition root, routing, platform glue
             |
   +---------+-----------+
   v                     v
features_auth      features_bookmarks     UI + state (presentation)
   |                     |
   v                     v
 auth              bookmarks_data         adapters (Firebase, Firestore)
   |                     |        \
   |                     v         v
   |              bookmarks_domain  metadata   domain model, use cases / page metadata
   |                     |            |
   +----------+----------+------------+
              v
            core                          shared primitives
```

Dependency rule: dependencies point downward only. Domain and `core` packages are pure Dart and never import Flutter or Firebase; adapters implement domain interfaces; features depend on domain and adapters' interfaces, and only `app/` wires concrete implementations together. The exact edges are defined by each package's `pubspec.yaml` and the design doc.

## Layout

```
app/                  Flutter app (android, ios, macos, web)
packages/             Pub workspace members (core, bookmarks_domain, metadata,
                      auth, bookmarks_data, features_auth, features_bookmarks)
firebase/             Firestore rules, emulator config, rules tests
native/               Native code shared with share extensions (Swift package)
tool/                 Check and test scripts (also used by CI)
docs/superpowers/specs/  Design documents
.github/workflows/    CI
```

## Checks

Run from the repo root:

| Command | What it does |
| --- | --- |
| `tool/check.sh` | pub get, format check, analyze, tests for every package |
| `tool/rules_test.sh` | Firestore rules tests on the emulator (`demo-bookmark`, no real project) |
| `tool/swift_test.sh` | `swift test` for `native/BookmarkShareCore` (skips if absent) |
| `tool/android_unit_test.sh` | Android JVM unit tests |
| `DEVICE=<id> tool/e2e.sh` | Integration tests against Auth + Firestore emulators (`EMULATOR_HOST` defaults to `localhost`; use `10.0.2.2` on the Android emulator) |

Rules tests and e2e need Node 20 and Java 17. CI runs all of these in `.github/workflows/ci.yaml`.

## Design

See [docs/superpowers/specs/2026-11-14-bookmark-app-design.md](docs/superpowers/specs/2026-11-14-bookmark-app-design.md). Firebase details: [firebase/README.md](firebase/README.md).

## Status and known gaps

<!-- Owner to fill in. -->
