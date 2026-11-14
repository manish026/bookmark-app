import BookmarkShareCore
import FlutterMacOS

/// MethodChannel `dev.bookmarkinbox.app/inbox` over the App Group inbox
/// (logic in InboxStore). Two-phase so a crash never loses a share:
/// - `drainBegin` (no args) -> `{"token": String, "items": [{url, queuedAt (ms
///   epoch int), uid? (omitted for guest saves)}]}`. Moves pending entries
///   into `inbox.processing-<token>` without deleting them, and re-includes
///   any older batch that was never committed.
/// - `drainCommit` (`{"token": String}`) deletes that batch. Idempotent; an
///   unknown token succeeds.
enum InboxChannel {
    static func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: ShareConstants.inboxChannel, binaryMessenger: messenger)
        channel.setMethodCallHandler { call, result in
            // No App Group (unsigned build): nothing can have been queued.
            let store = InboxStore.appGroup(ShareConstants.appGroup)
            do {
                switch call.method {
                case "drainBegin":
                    guard let store else {
                        result(["token": UUID().uuidString, "items": [[String: Any]]()] as [String: Any])
                        return
                    }
                    result(try store.drainBegin().channelMap)
                case "drainCommit":
                    guard let token = (call.arguments as? [String: Any])?["token"] as? String else {
                        result(FlutterError(code: "bad_args", message: "drainCommit needs {token: String}", details: nil))
                        return
                    }
                    try store?.drainCommit(token: token)
                    result(nil)
                default:
                    result(FlutterMethodNotImplemented)
                }
            } catch {
                result(FlutterError(code: "inbox_io", message: "\(error)", details: nil))
            }
        }
    }
}
