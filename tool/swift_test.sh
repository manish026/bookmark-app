#!/usr/bin/env bash
# Unit tests for the shared Swift package used by the iOS/macOS share extension.
set -euo pipefail

dir="$(dirname "$0")/../native/BookmarkShareCore"

if [ ! -d "$dir" ]; then
  echo "SKIP: native/BookmarkShareCore does not exist; nothing to test."
  exit 0
fi

cd "$dir"
swift test
