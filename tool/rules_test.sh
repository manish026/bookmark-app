#!/usr/bin/env bash
# Firestore security rules tests against the local emulator (no real project).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/firebase_cli.sh
source "$root/tool/lib/firebase_cli.sh"

cd "$root/firebase"
npm ci
"${firebase_cli[@]}" emulators:exec --only firestore --project demo-bookmark "npm test"
