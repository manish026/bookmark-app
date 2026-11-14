// Shared by the iOS and macOS ShareExtension targets (the macOS project
// references this file). Keep it free of UIKit/AppKit.

import BookmarkShareCore
import FirebaseAuth
import FirebaseCore
import Foundation
import UniformTypeIdentifiers

/// Builds the save pipeline for one share-extension invocation.
enum ShareEnvironment {
    static func makeCoordinator() -> ShareSaveCoordinator {
        let inbox = InboxStore.appGroup(ShareConstants.appGroup)
        guard let projectId = configureFirebase() else {
            return ShareSaveCoordinator(tokenProvider: SignedOutTokenProvider(), client: nil, inbox: inbox)
        }
        let auth = Auth.auth()
        let tokenProvider: TokenProvider
        if let group = Bundle.main.object(forInfoDictionaryKey: ShareConstants.keychainGroupInfoKey) as? String,
           (try? auth.useUserAccessGroup(group)) != nil {
            tokenProvider = FirebaseTokenProvider(auth: auth)
        } else {
            // Without the shared keychain group the app's session is invisible.
            tokenProvider = SignedOutTokenProvider()
        }
        return ShareSaveCoordinator(
            tokenProvider: tokenProvider,
            client: FirestoreRestClient(projectId: projectId, transport: URLSessionTransport()),
            inbox: inbox
        )
    }

    /// Configures the default FirebaseApp from the extension bundle's
    /// GoogleService-Info.plist. Returns the project id, or nil when the plist
    /// is missing (FirebaseApp.configure() would crash in that case).
    private static func configureFirebase() -> String? {
        if let app = FirebaseApp.app() { return app.options.projectID }
        guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
              let options = FirebaseOptions(contentsOfFile: path),
              let projectId = options.projectID else { return nil }
        FirebaseApp.configure(options: options)
        return projectId
    }

    /// Loads URL and text attachments in the order the host app supplied them.
    static func loadItems(from context: NSExtensionContext?) async -> [SharedItem] {
        var items: [SharedItem] = []
        let inputItems = context?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        for extensionItem in inputItems {
            for provider in extensionItem.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                   let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.url.identifier),
                   let url = asURL(loaded) {
                    items.append(.url(url))
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let loaded = try? await provider.loadItem(forTypeIdentifier: UTType.plainText.identifier),
                          let text = asString(loaded) {
                    items.append(.text(text))
                }
            }
            if let text = extensionItem.attributedContentText?.string, !text.isEmpty {
                items.append(.text(text))
            }
        }
        return items
    }

    private static func asURL(_ item: NSSecureCoding) -> URL? {
        switch item {
        case let url as URL: return url
        case let data as Data: return URL(dataRepresentation: data, relativeTo: nil)
        case let string as String: return URL(string: string)
        default: return nil
        }
    }

    private static func asString(_ item: NSSecureCoding) -> String? {
        switch item {
        case let string as String: return string
        case let data as Data: return String(data: data, encoding: .utf8)
        default: return nil
        }
    }

    /// User-facing confirmation for a result.
    static func message(for result: ShareSaveResult) -> String {
        switch result {
        case .saved: return "Saved ✓"
        // Guest mode: identical to a synced save. Never mention signing in.
        case .savedLocally(.guest): return "Saved ✓"
        case .savedLocally(.offline), .savedLocally(.writeFailed): return "Saved, will sync"
        case .invalid: return "No web link found to save"
        case .failed: return "Couldn't save this link"
        }
    }
}

/// Reads the Firebase Auth session the Flutter app stored in the shared
/// keychain access group.
struct FirebaseTokenProvider: TokenProvider, @unchecked Sendable {
    let auth: Auth

    func currentUid() -> String? { auth.currentUser?.uid }

    func session() async throws -> AuthSession? {
        guard let user = auth.currentUser else { return nil }
        let token = try await user.getIDToken()
        return AuthSession(uid: user.uid, idToken: token)
    }
}

/// Used when Firebase or the shared keychain is unavailable: every save goes to the inbox as a guest save.
struct SignedOutTokenProvider: TokenProvider {
    func currentUid() -> String? { nil }
    func session() async throws -> AuthSession? { nil }
}
