#!/usr/bin/env bash
# Android JVM unit tests (debug variant).
set -euo pipefail

cd "$(dirname "$0")/../app/android"

# Git ignores the Gradle wrapper; Flutter writes it, but only when it builds.
[ -x gradlew ] || (cd .. && flutter build apk --config-only --debug)

./gradlew testDebugUnitTest
