import BookmarkShareCore
import FlutterMacOS

/// MethodChannel `dev.bookmarkinbox.app/inbox`, method `drain`:
/// returns and clears the share extension's App Group fallback inbox as
/// `List<Map{url, queuedAt (ms epoch), uid?}>`. Logic lives in InboxStore.
enum InboxChannel {
    static func register(with messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(name: ShareConstants.inboxChannel, binaryMessenger: messenger)
        channel.setMethodCallHandler { call, result in
            guard call.method == "drain" else {
                result(FlutterMethodNotImplemented)
                return
            }
            // No App Group (unsigned build): nothing can have been queued.
            guard let store = InboxStore.appGroup(ShareConstants.appGroup) else {
                result([[String: Any]]())
                return
            }
            do {
                result(try store.drain().map(\.channelMap))
            } catch {
                result(FlutterError(code: "inbox_io", message: "\(error)", details: nil))
            }
        }
    }
}
