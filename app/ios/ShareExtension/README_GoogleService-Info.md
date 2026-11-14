# GoogleService-Info.plist for the Share Extension

This folder intentionally has **no** `GoogleService-Info.plist`. No placeholder
plist is checked in, because a fake one would make Firebase talk to a
non-existent project.

The extension reads `GoogleService-Info.plist` from **its own bundle**. To enable
direct Firestore saves:

1. Download the Apple app config from the Firebase console (Project settings ->
   Your apps -> the Apple app registered as `dev.bookmarkinbox.app`).
2. In Xcode, drag the file into the project and tick **both** the `Runner` and
   `ShareExtension` targets (or put a copy in `Runner/` and `ShareExtension/`
   and add each to its target's Copy Bundle Resources).

Without the file the extension still works: every share is stored in the App
Group inbox and shows "Saved, will sync"; the app imports it on next launch.
See `../SHARE_EXTENSION.md`.
