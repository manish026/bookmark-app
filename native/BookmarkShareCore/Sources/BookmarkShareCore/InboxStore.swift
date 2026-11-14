import Foundation

/// A share queued in the App Group inbox.
public struct InboxEntry: Codable, Equatable, Sendable {
    public let url: String
    /// Milliseconds since the Unix epoch.
    public let queuedAt: Int64
    /// Signed-in uid at save time; nil for guest saves (no session).
    public let uid: String?
    /// Lets the share extension remove its own entry after the Firestore write
    /// succeeded. Nil for entries written before ids existed. Never sent to Dart.
    public let id: String?

    public init(url: String, queuedAt: Int64, uid: String?, id: String? = nil) {
        self.url = url
        self.queuedAt = queuedAt
        self.uid = uid
        self.id = id
    }

    /// One item of the `drainBegin` reply on MethodChannel
    /// `dev.bookmarkinbox.app/inbox`: `{url, queuedAt, uid?}` (uid omitted for
    /// guest saves).
    public var channelMap: [String: Any] {
        var map: [String: Any] = ["url": url, "queuedAt": queuedAt]
        if let uid { map["uid"] = uid }
        return map
    }
}

/// Entries handed to the app by `drainBegin`, held on disk until
/// `drainCommit(token:)`.
public struct InboxBatch: Sendable {
    public let token: String
    public let entries: [InboxEntry]

    /// `drainBegin` reply: `{"token": String, "items": [{url, queuedAt, uid?}]}`.
    public var channelMap: [String: Any] {
        ["token": token, "items": entries.map(\.channelMap)]
    }
}

public enum InboxStoreError: Error, Equatable {
    case io(String)
}

/// File-based inbox in the App Group container, shared by the share extension
/// (enqueue, remove) and the Runner app (drainBegin, drainCommit). JSON lines,
/// one entry per line. An exclusive `flock` on a sidecar lock file serialises
/// the processes so no entry is lost.
///
/// Draining is two-phase so a crash never loses entries: `drainBegin` moves
/// the pending lines into `inbox.processing-<token>` (merging in any older
/// uncommitted processing files, which are therefore re-delivered), and only
/// `drainCommit(token:)` deletes that file. Delivery is at-least-once; the
/// Dart side dedupes identical url+uid pairs.
public final class InboxStore: @unchecked Sendable {
    public static let fileName = "share_inbox.jsonl"
    public static let processingPrefix = "inbox.processing-"
    private static let lockName = "share_inbox.lock"
    private static let tempPrefix = "inbox.tmp-"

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

    /// Removes pending entries with this `id`. Entries already moved to a
    /// processing file by `drainBegin` are left alone (the app owns them now;
    /// re-saving is harmless). Every other line is kept byte-for-byte.
    public func remove(id: String) throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try withLock {
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return }
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            let lines = data.split(separator: 0x0A, omittingEmptySubsequences: true)
            let kept = lines.filter { (try? decoder.decode(InboxEntry.self, from: Data($0)))?.id != id }
            guard kept.count != lines.count else { return }
            try replace(fileURL, with: kept)
        }
    }

    /// Hands every queued entry to the app without deleting anything: pending
    /// lines plus those of older uncommitted batches move into one new
    /// processing file named by the returned token. Malformed lines are dropped.
    public func drainBegin() throws -> InboxBatch {
        let token = UUID().uuidString
        // Nothing was ever queued. Also avoids creating directories in a group
        // container this process may not be entitled to (macOS returns a URL
        // for un-entitled groups).
        guard FileManager.default.fileExists(atPath: directory.path) else {
            return InboxBatch(token: token, entries: [])
        }
        return try withLock {
            let fm = FileManager.default
            let older = try fm.contentsOfDirectory(atPath: directory.path)
                .filter { $0.hasPrefix(Self.processingPrefix) }
                .map { directory.appendingPathComponent($0) }
                .sorted { (modificationDate($0), $0.lastPathComponent) < (modificationDate($1), $1.lastPathComponent) }
            var sources = older
            if fm.fileExists(atPath: fileURL.path) { sources.append(fileURL) }

            let decoder = JSONDecoder()
            var lines: [Data] = []
            var entries: [InboxEntry] = []
            for source in sources {
                for line in try Data(contentsOf: source).split(separator: 0x0A) {
                    guard let entry = try? decoder.decode(InboxEntry.self, from: Data(line)) else { continue }
                    lines.append(Data(line))
                    entries.append(entry)
                }
            }
            if !entries.isEmpty {
                // Written and renamed before any source is deleted: a crash in
                // between only causes a re-delivery.
                try replace(directory.appendingPathComponent(Self.processingPrefix + token), with: lines)
            }
            for source in sources { try fm.removeItem(at: source) }
            return InboxBatch(token: token, entries: entries)
        }
    }

    /// Deletes the processing file of `token`. Idempotent; an unknown or
    /// malformed token is a no-op success.
    public func drainCommit(token: String) throws {
        // Only canonical UUIDs name files, so a token can never escape the directory.
        guard let uuid = UUID(uuidString: token), uuid.uuidString == token else { return }
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try withLock {
            let file = directory.appendingPathComponent(Self.processingPrefix + token)
            if FileManager.default.fileExists(atPath: file.path) {
                try FileManager.default.removeItem(at: file)
            }
        }
    }

    private func modificationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }

    /// Atomically replaces `target` with `lines` (temp file + rename).
    private func replace<C: Collection>(_ target: URL, with lines: C) throws where C.Element: DataProtocol {
        var data = Data()
        for line in lines {
            data.append(contentsOf: line)
            data.append(0x0A)
        }
        let temp = directory.appendingPathComponent(Self.tempPrefix + UUID().uuidString)
        do {
            try data.write(to: temp)
            guard rename(temp.path, target.path) == 0 else { throw InboxStoreError.io("rename failed: errno \(errno)") }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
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
