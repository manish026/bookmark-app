import CryptoKit
import Foundation

/// Bookmark document id: lowercase hex SHA-256 of the UTF-8 normalised URL.
/// Must match the Dart implementation so both clients write the same document.
public enum BookmarkId {
    public static func sha256Hex(_ normalizedUrl: String) -> String {
        SHA256.hash(data: Data(normalizedUrl.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
