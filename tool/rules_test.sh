#!/usr/bin/env bash
# Firestore security rules tests against the local emulator (no real project).
set -euo pipefail

cd "$(dirname "$0")/../firebase"

npm ci
npx firebase emulators:exec --only firestore --project demo-bookmark "npm test"
