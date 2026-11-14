#!/usr/bin/env bash
# Android JVM unit tests (debug variant).
set -euo pipefail

cd "$(dirname "$0")/../app/android"

./gradlew testDebugUnitTest
