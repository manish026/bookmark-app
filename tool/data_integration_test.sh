#!/usr/bin/env bash
# bookmarks_data repository integration test (app/integration_test/
# data_firestore_emulator_test.dart, run in the app's runner) against the
# Auth + Firestore emulators. integration_test needs a device or simulator, like tool/e2e.sh.
# Usage: DEVICE=<flutter device id> [EMULATOR_HOST=<host>] tool/data_integration_test.sh
#   Android emulator: DEVICE=emulator-5554 EMULATOR_HOST=10.0.2.2
#   Desktop/web/iOS simulator: EMULATOR_HOST defaults to localhost.
set -euo pipefail

if [ -z "${DEVICE:-}" ]; then
  cat >&2 <<'USAGE'
DEVICE is required.
Usage: DEVICE=<flutter device id> [EMULATOR_HOST=<host>] tool/data_integration_test.sh
  List devices with: flutter devices
  Android emulator:  DEVICE=emulator-5554 EMULATOR_HOST=10.0.2.2 tool/data_integration_test.sh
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

cd "$root/firebase"
"${firebase_cli[@]}" emulators:exec --only auth,firestore --project demo-bookmark \
  "cd '$root/app' && flutter test integration_test/data_firestore_emulator_test.dart -d '$DEVICE' --dart-define=EMULATOR_HOST=$host"
