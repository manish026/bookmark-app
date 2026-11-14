# Sourced helper: selects the Firebase CLI. Requires Java >= 21 (Firebase CLI 15.x).
# The firebase/ npm project only holds the rules-test SDKs (no CLI), so use the
# Firebase CLI from PATH, else fetch the pinned firebase-tools through npx.
# Single source of truth for the pinned version; override with the env var.
FIREBASE_TOOLS_VERSION="${FIREBASE_TOOLS_VERSION:-15.36.0}"
if command -v firebase >/dev/null 2>&1; then
  firebase_cli=(firebase)
else
  firebase_cli=(npx --yes "firebase-tools@${FIREBASE_TOOLS_VERSION}")
fi
