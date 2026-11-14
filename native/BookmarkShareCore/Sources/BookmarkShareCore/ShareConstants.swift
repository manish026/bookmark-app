/// Identifiers shared by the Runner apps and the share extensions.
public enum ShareConstants {
    /// App Group holding the fallback inbox.
    public static let appGroup = "group.dev.bookmarkinbox.app"
    /// MethodChannel the Flutter app calls `drainBegin` / `drainCommit` on.
    public static let inboxChannel = "dev.bookmarkinbox.app/inbox"
    /// Info.plist key whose value is `$(AppIdentifierPrefix)dev.bookmarkinbox.app.shared`.
    public static let keychainGroupInfoKey = "BookmarkKeychainAccessGroup"
}
