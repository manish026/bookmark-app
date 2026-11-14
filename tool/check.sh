#!/usr/bin/env bash
# Static checks and unit tests for the whole workspace. Run from anywhere.
set -euo pipefail

cd "$(dirname "$0")/.."

step() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nFAILED: %s\n' "$*" >&2; exit 1; }

step "flutter pub get"
flutter pub get || fail "flutter pub get"

step "dart format (check only)"
# Only hand-written source dirs: never generated output such as build/ or
# platform folders (they contain third-party code).
format_dirs=()
for pkg in app packages/*; do
  for d in lib test integration_test; do
    [ -d "$pkg/$d" ] && format_dirs+=("$pkg/$d")
  done
done
dart format --output=none --set-exit-if-changed "${format_dirs[@]}" \
  || fail "dart format: files need formatting (run: dart format on the listed files)"

step "flutter analyze (fatal on infos)"
flutter analyze --fatal-infos --fatal-warnings || fail "flutter analyze"

for dir in packages/* app; do
  [ -d "$dir/test" ] || continue
  name="$(basename "$dir")"
  if grep -qE '^[[:space:]]+sdk:[[:space:]]*flutter[[:space:]]*$' "$dir/pubspec.yaml"; then
    step "flutter test: $name"
    (cd "$dir" && flutter test) || fail "flutter test in package '$name' ($dir)"
  else
    step "dart test: $name"
    (cd "$dir" && dart test) || fail "dart test in package '$name' ($dir)"
  fi
done

printf '\nAll checks passed.\n'
