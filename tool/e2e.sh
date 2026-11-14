#!/usr/bin/env bash
# Integration tests against the Auth + Firestore emulators.
# Usage: DEVICE=<flutter device id> [EMULATOR_HOST=<host>] tool/e2e.sh
#   Android emulator: DEVICE=emulator-5554 EMULATOR_HOST=10.0.2.2
#   Desktop/web/iOS simulator: EMULATOR_HOST defaults to localhost.
set -euo pipefail

if [ -z "${DEVICE:-}" ]; then
  cat >&2 <<'USAGE'
DEVICE is required.
Usage: DEVICE=<flutter device id> [EMULATOR_HOST=<host>] tool/e2e.sh
  List devices with: flutter devices
  Android emulator:  DEVICE=emulator-5554 EMULATOR_HOST=10.0.2.2 tool/e2e.sh
USAGE
  exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
host="${EMULATOR_HOST:-localhost}"

# The firebase/ npm project only holds the rules-test SDKs (no CLI), so use
# the Firebase CLI from PATH, else fetch firebase-tools through npx.
if command -v firebase >/dev/null 2>&1; then
  firebase_cli=(firebase)
else
  firebase_cli=(npx --yes firebase-tools)
fi

# The iOS/macOS Firebase SDK aborts at Firebase.initializeApp unless the API
# key looks like a real one ("AIza" + 35 chars). The emulators accept any key,
# so pass a well-formed placeholder (no real project is involved).
api_key="${FIREBASE_API_KEY:-AIzaSyDemoE2eEmulatorOnlyKeyNotReal0000}"

cd "$root/firebase"
"${firebase_cli[@]}" emulators:exec --only auth,firestore --project demo-bookmark \
  "cd '$root/app' && flutter test integration_test -d '$DEVICE' --dart-define=USE_EMULATOR=true --dart-define=EMULATOR_HOST=$host --dart-define=FIREBASE_API_KEY=$api_key"
