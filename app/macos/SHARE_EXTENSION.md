# macOS Share Extension

This is the same design as iOS (see `../ios/SHARE_EXTENSION.md`, which covers
the Firestore fields, rules, the keychain group string and the
`GoogleService-Info.plist` steps). The target is `ShareExtension`, with
bundle id `dev.bookmarkinbox.app.ShareExtension`.

## What is in the repo

| Piece | Location |
|---|---|
| Extension UI and entry point (AppKit) | `macos/ShareExtension/ShareViewController.swift` |
| Firebase wiring and item loading | `ios/ShareExtension/ShareEnvironment.swift`; the macOS target references this same file |
| Inbox MethodChannel `dev.bookmarkinbox.app/inbox` `drainBegin` / `drainCommit` | `macos/Runner/InboxChannel.swift`, registered in `MainFlutterWindow.swift` |
| Entitlements with a team | `Runner/DebugProfile.entitlements`, `Runner/Release.entitlements`, `ShareExtension/ShareExtension.entitlements`: sandbox, network client, App Group, keychain access group |
| Entitlements without a team | the `*-NoTeam.entitlements` variants: sandbox and network client only |
| Script | `native/tools/add_share_extension.rb macos` (idempotent) |

### Why there are `-NoTeam` entitlements

On macOS, Xcode refuses to build (not just to run) a target whose entitlements
include `keychain-access-groups` or `application-groups` unless a development
team is set. To keep `flutter build macos` and `flutter run -d macos` working
before the Apple account exists, `CODE_SIGN_ENTITLEMENTS` is set to
`...$(BOOKMARK_NO_TEAM_SUFFIX_$(DEVELOPMENT_TEAM)).entitlements`:

- **While `DEVELOPMENT_TEAM` is empty**, this resolves to the `-NoTeam` file.
- **As soon as you pick a team**, it resolves to the full file. You don't need
  to edit anything else.

Until a team is selected, the macOS extension cannot reach the App Group or
the shared keychain. Shares therefore report "Couldn't save this link"
(the inbox is unreachable, so even a guest save fails). Firebase
Auth persistence on macOS also needs the keychain entitlement, so sign-in on
macOS needs the team too.

Builds verified without an Apple account: `flutter build macos --debug` (the
app embeds `Contents/PlugIns/ShareExtension.appex`) and
`xcodebuild -scheme ShareExtension -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build`.

## Steps that need the Apple Developer account

1. Open `macos/Runner.xcworkspace` and select your team for **Runner** and
   **ShareExtension** in all configurations. Signing is Automatic.
2. **App Group.** The ID is `group.dev.bookmarkinbox.app`. On macOS, a
   `group.`-prefixed App Group needs a provisioning profile that contains it.
   Automatic signing registers the group on macOS 15 and later. If you target
   an older macOS, or provisioning fails, the alternative is
   `<TEAMID>.dev.bookmarkinbox.app`. Changing it means editing the
   entitlements and `ShareConstants.appGroup` in `native/BookmarkShareCore`
   together.
3. **Keychain Sharing.** The group is
   `$(AppIdentifierPrefix)dev.bookmarkinbox.app.shared`, and Flutter must pass
   `<TEAMID>.dev.bookmarkinbox.app.shared` to `configureSharedKeychain`.
4. Add the real `GoogleService-Info.plist` to both targets (see
   `ShareExtension/README_GoogleService-Info.md`).

## Testing

1. Run the app once (`flutter run -d macos`) so macOS registers the extension,
   and sign in.
2. Enable the extension in System Settings, then General, Login Items &
   Extensions, then Sharing, and tick "Bookmark Inbox".
3. In Safari, use Share, then Bookmark Inbox. Expected: "Saved ✓". With Wi-Fi
   off, expected: "Saved, will sync"; the app imports the link on next launch
   through `drainBegin` / `drainCommit` (two-phase, see
   `../ios/SHARE_EXTENSION.md`, "Known limits").
4. Guest mode (not signed in): the share shows "Saved ✓", exactly like a synced
   save, and never mentions signing in. The link goes to the inbox without a
   `uid` and the app imports it into the guest store on launch or foreground.
   Outcome table: see `../ios/SHARE_EXTENSION.md`, "Guest mode behaviour".
