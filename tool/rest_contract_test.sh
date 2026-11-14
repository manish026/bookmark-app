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

# shellcheck source=lib/firebase_cli.sh
source "$root/tool/lib/firebase_cli.sh"

(cd "$root/native/BookmarkShareCore" && swift test)

cd "$root/firebase"
npm ci
"${firebase_cli[@]}" emulators:exec --only auth,firestore --project demo-bookmark \
  "node --test test/rest_contract.test.js"
