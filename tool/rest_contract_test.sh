#!/usr/bin/env bash
# REST contract test: the Swift share-extension client (native/BookmarkShareCore)
# builds the Firestore REST requests, and firebase/test/rest_contract.test.js
# replays them against the Auth + Firestore emulators and the real rules.
#
# macOS only: the Swift package needs the Apple toolchain (swift test), and it
# is what generates Tests/Fixtures/generated/rest_requests.json.
set -euo pipefail

if [ "$(uname -s)" != "Darwin" ]; then
  echo "rest_contract_test.sh is macOS-only (needs 'swift test' on Apple platforms)." >&2
  exit 2
fi

root="$(cd "$(dirname "$0")/.." && pwd)"

# The firebase/ npm project only holds the rules-test SDKs (no CLI), so use
# the Firebase CLI from PATH, else fetch firebase-tools through npx.
if command -v firebase >/dev/null 2>&1; then
  firebase_cli=(firebase)
else
  firebase_cli=(npx --yes firebase-tools)
fi

(cd "$root/native/BookmarkShareCore" && swift test)

cd "$root/firebase"
npm ci
"${firebase_cli[@]}" emulators:exec --only auth,firestore --project demo-bookmark \
  "node --test test/rest_contract.test.js"
