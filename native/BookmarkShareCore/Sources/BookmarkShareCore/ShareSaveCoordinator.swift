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

/// Orchestrates one share: normalise, write to Firestore, else queue.
public struct ShareSaveCoordinator: Sendable {
    private let tokenProvider: TokenProvider
    private let client: FirestoreRestClient?
    private let inbox: InboxStore?
    private let now: @Sendable () -> Date
    private let tokenTimeout: TimeInterval

    /// - Parameters:
    ///   - client: nil when Firebase is not configured (no GoogleService-Info.plist).
    ///   - inbox: nil when the App Group container is unavailable.
    public init(
        tokenProvider: TokenProvider,
        client: FirestoreRestClient?,
        inbox: InboxStore?,
        tokenTimeout: TimeInterval = 8,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.tokenProvider = tokenProvider
        self.client = client
        self.inbox = inbox
        self.tokenTimeout = tokenTimeout
        self.now = now
    }

    public func save(rawURL: String) async -> ShareSaveResult {
        guard let normalized = UrlNormalizer.normalize(rawURL) else { return .invalid }
        let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let client else {
            return enqueue(url: url, uid: tokenProvider.currentUid(), reason: .guest)
        }
        let session: AuthSession?
        do {
            session = try await withTimeout(tokenTimeout) { try await tokenProvider.session() }
        } catch {
            // No stored user (e.g. "no current user") is guest mode; a stored
            // user whose token could not be fetched is a network problem.
            let uid = tokenProvider.currentUid()
            return enqueue(url: url, uid: uid, reason: uid == nil ? .guest : .offline)
        }
        guard let session else {
            return enqueue(url: url, uid: nil, reason: .guest)
        }

        let bookmark = NewSharedBookmark(
            id: BookmarkId.sha256Hex(normalized),
            url: url,
            normalizedUrl: normalized,
            source: SourceDetector.fromNormalizedUrl(normalized)
        )
        do {
            _ = try await client.createIfAbsent(uid: session.uid, idToken: session.idToken, bookmark: bookmark)
            return .saved
        } catch {
            let reason: SavedLocallyReason = error is FirestoreRestError ? .writeFailed : .offline
            return enqueue(url: url, uid: session.uid, reason: reason)
        }
    }

    private func enqueue(url: String, uid: String?, reason: SavedLocallyReason) -> ShareSaveResult {
        guard let inbox else { return .failed }
        let entry = InboxEntry(url: url, queuedAt: Int64(now().timeIntervalSince1970 * 1000), uid: uid)
        do {
            try inbox.enqueue(entry)
            return .savedLocally(reason)
        } catch {
            return .failed
        }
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
