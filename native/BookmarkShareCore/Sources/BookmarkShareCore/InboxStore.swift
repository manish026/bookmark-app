import Foundation

/// A URL the share extension could not write to Firestore.
public struct InboxEntry: Codable, Equatable, Sendable {
    public let url: String
    /// Milliseconds since the Unix epoch.
    public let queuedAt: Int64
    /// Signed-in uid at save time; nil for guest saves (no session).
    public let uid: String?

    public init(url: String, queuedAt: Int64, uid: String?) {
        self.url = url
        self.queuedAt = queuedAt
        self.uid = uid
    }

    /// Shape returned over MethodChannel `dev.bookmarkinbox.app/inbox` `drain`:
    /// `{url, queuedAt, uid?}` (uid omitted for guest saves).
    public var channelMap: [String: Any] {
        var map: [String: Any] = ["url": url, "queuedAt": queuedAt]
        if let uid { map["uid"] = uid }
        return map
    }
}

public enum InboxStoreError: Error, Equatable {
    case io(String)
}

/// File-based fallback inbox in the App Group container, shared by the share
/// extension (enqueue) and the Runner app (drain). JSON lines, one entry per
/// line. An exclusive `flock` on a sidecar lock file serialises the two
/// processes so no entry is lost or returned twice.
public final class InboxStore: @unchecked Sendable {
    public static let fileName = "share_inbox.jsonl"
    private static let lockName = "share_inbox.lock"

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Store in the App Group container, or nil when the group is unavailable
    /// (missing entitlement, e.g. unsigned builds).
    public static func appGroup(_ identifier: String) -> InboxStore? {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: identifier
        ) else { return nil }
        return InboxStore(directory: container.appendingPathComponent("ShareInbox", isDirectory: true))
    }

    private var fileURL: URL { directory.appendingPathComponent(Self.fileName) }

    public func enqueue(_ entry: InboxEntry) throws {
        var line = try JSONEncoder().encode(entry)
        line.append(0x0A)
        try withLock {
            let fd = open(fileURL.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
            guard fd >= 0 else { throw InboxStoreError.io("open failed: errno \(errno)") }
            defer { close(fd) }
            let written = line.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
            guard written == line.count else { throw InboxStoreError.io("short write: errno \(errno)") }
        }
    }

    /// Returns every queued entry in save order and removes them.
    /// Malformed lines are skipped rather than blocking the rest.
    public func drain() throws -> [InboxEntry] {
        // Nothing was ever queued. Also avoids creating directories in a group
        // container this process may not be entitled to (macOS returns a URL
        // for un-entitled groups).
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try withLock {
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            let entries = data.split(separator: 0x0A).compactMap { try? decoder.decode(InboxEntry.self, from: Data($0)) }
            try FileManager.default.removeItem(at: fileURL)
            return entries
        }
    }

    private func withLock<T>(_ body: () throws -> T) throws -> T {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw InboxStoreError.io("cannot create inbox directory: \(error)")
        }
        let lockPath = directory.appendingPathComponent(Self.lockName).path
        let fd = open(lockPath, O_RDWR | O_CREAT, 0o600)
        guard fd >= 0 else { throw InboxStoreError.io("lock open failed: errno \(errno)") }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw InboxStoreError.io("flock failed: errno \(errno)") }
        defer { flock(fd, LOCK_UN) }
        return try body()
    }
}
