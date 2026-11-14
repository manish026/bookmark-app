import Foundation

/// The signed-in user as seen by the share extension.
public struct AuthSession: Equatable, Sendable {
    public let uid: String
    public let idToken: String

    public init(uid: String, idToken: String) {
        self.uid = uid
        self.idToken = idToken
    }
}

/// Supplies the shared Firebase Auth session (implemented with the Firebase
/// Auth SDK in the extension target, faked in tests).
public protocol TokenProvider: Sendable {
    /// uid of the stored user without network access, or nil when signed out.
    func currentUid() -> String?
    /// Fresh ID token for the current user; nil when signed out. May refresh
    /// over the network and therefore throw.
    func session() async throws -> AuthSession?
}

/// Why a save went to the App Group inbox instead of Firestore.
public enum SavedLocallyReason: Equatable, Sendable {
    /// No signed-in session (guest mode, or Firebase not configured). The
    /// normal guest path: the app drains the inbox into the guest store.
    case guest
    /// A session existed but the token or the write could not reach the network.
    case offline
    /// A session existed but Firestore rejected the write (HTTP error).
    case writeFailed
}

public enum ShareSaveResult: Equatable, Sendable {
    /// Written to Firestore (or already there).
    case saved
    /// Stored in the App Group inbox; the app imports it on next launch.
    case savedLocally(SavedLocallyReason)
    /// No http(s) URL could be normalised.
    case invalid
    /// Neither Firestore nor the inbox accepted the save.
    case failed

    /// True when the user should see the plain "Saved" confirmation: a synced
    /// save, or a guest save (which is a normal success, not a fallback).
    public var isSilentSuccess: Bool {
        switch self {
        case .saved, .savedLocally(.guest): return true
        default: return false
        }
    }
}

/// Orchestrates one share: normalise, queue in the inbox, write to
/// Firestore, then drop the queued entry.
///
/// The inbox entry is written first (fast, local) so a share survives the
/// extension being killed during the up to ~18 s network path (token timeout
/// plus request). After a successful write the entry is removed by its id. If
/// the app drained it in the meantime, removal is a no-op and the app re-saves
/// the same deterministic document id, which is harmless. The entry is tagged
/// with the uid stored at share time (`currentUid()`).
public struct ShareSaveCoordinator: Sendable {
    private let tokenProvider: TokenProvider
    private let client: FirestoreRestClient?
    private let inbox: InboxStore?
    private let now: @Sendable () -> Date
    private let tokenTimeout: TimeInterval
    private let makeEntryId: @Sendable () -> String

    /// - Parameters:
    ///   - client: nil when Firebase is not configured (no GoogleService-Info.plist).
    ///   - inbox: nil when the App Group container is unavailable.
    ///   - makeEntryId: id of the queued inbox entry (injectable for tests).
    public init(
        tokenProvider: TokenProvider,
        client: FirestoreRestClient?,
        inbox: InboxStore?,
        tokenTimeout: TimeInterval = 8,
        now: @escaping @Sendable () -> Date = Date.init,
        makeEntryId: @escaping @Sendable () -> String = { UUID().uuidString }
    ) {
        self.tokenProvider = tokenProvider
        self.client = client
        self.inbox = inbox
        self.tokenTimeout = tokenTimeout
        self.now = now
        self.makeEntryId = makeEntryId
    }

    public func save(rawURL: String) async -> ShareSaveResult {
        guard let normalized = UrlNormalizer.normalize(rawURL) else { return .invalid }
        let url = UrlNormalizer.trimmed(rawURL)

        // Durable before any network call.
        let entry = InboxEntry(
            url: url,
            queuedAt: Int64(now().timeIntervalSince1970 * 1000),
            uid: tokenProvider.currentUid(),
            id: makeEntryId()
        )
        let queued: Bool
        do {
            guard let inbox else { throw InboxStoreError.io("no App Group inbox") }
            try inbox.enqueue(entry)
            queued = true
        } catch {
            queued = false
        }
        func local(_ reason: SavedLocallyReason) -> ShareSaveResult {
            queued ? .savedLocally(reason) : .failed
        }

        guard let client else { return local(.guest) }
        let session: AuthSession?
        do {
            session = try await withTimeout(tokenTimeout) { try await tokenProvider.session() }
        } catch {
            // No stored user (e.g. "no current user") is guest mode; a stored
            // user whose token could not be fetched is a network problem.
            return local(entry.uid == nil ? .guest : .offline)
        }
        guard let session else { return local(.guest) }

        let bookmark = NewSharedBookmark(
            id: BookmarkId.sha256Hex(normalized),
            url: url,
            normalizedUrl: normalized,
            source: SourceDetector.fromNormalizedUrl(normalized)
        )
        do {
            _ = try await client.createIfAbsent(uid: session.uid, idToken: session.idToken, bookmark: bookmark)
        } catch {
            return local(error is FirestoreRestError ? .writeFailed : .offline)
        }
        if queued, let id = entry.id {
            // Best effort: a leftover entry only causes a harmless re-save.
            try? inbox?.remove(id: id)
        }
        return .saved
    }
}

struct TimeoutError: Error {}

/// Resumes with whichever finishes first. Unlike a task group this does not
/// wait for an operation that ignores cancellation (the Firebase token call).
func withTimeout<T: Sendable>(_ seconds: TimeInterval, _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    let once = ResumeOnce<T>()
    return try await withCheckedThrowingContinuation { continuation in
        once.set(continuation)
        let work = Task {
            do { once.resume(.success(try await operation())) } catch { once.resume(.failure(error)) }
        }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            once.resume(.failure(TimeoutError()))
            work.cancel()
        }
    }
}

private final class ResumeOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?

    func set(_ c: CheckedContinuation<T, Error>) {
        lock.lock(); continuation = c; lock.unlock()
    }

    func resume(_ result: Result<T, Error>) {
        lock.lock()
        let c = continuation
        continuation = nil
        lock.unlock()
        c?.resume(with: result)
    }
}
