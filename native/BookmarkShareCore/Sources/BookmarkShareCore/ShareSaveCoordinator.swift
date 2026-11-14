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

public enum QueueReason: Equatable, Sendable {
    case notSignedIn
    case authFailed
    case writeFailed
}

public enum ShareSaveResult: Equatable, Sendable {
    /// Written to Firestore (or already there).
    case saved
    /// Stored in the App Group inbox; the app syncs it on next launch.
    case queuedForLater(QueueReason)
    /// No http(s) URL could be normalised.
    case invalid
    /// Neither Firestore nor the inbox accepted the save.
    case failed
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
            return enqueue(url: url, uid: tokenProvider.currentUid(), reason: .notSignedIn)
        }
        let session: AuthSession?
        do {
            session = try await withTimeout(tokenTimeout) { try await tokenProvider.session() }
        } catch {
            return enqueue(url: url, uid: tokenProvider.currentUid(), reason: .authFailed)
        }
        guard let session else {
            return enqueue(url: url, uid: nil, reason: .notSignedIn)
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
            return enqueue(url: url, uid: session.uid, reason: .writeFailed)
        }
    }

    private func enqueue(url: String, uid: String?, reason: QueueReason) -> ShareSaveResult {
        guard let inbox else { return .failed }
        let entry = InboxEntry(url: url, queuedAt: Int64(now().timeIntervalSince1970 * 1000), uid: uid)
        do {
            try inbox.enqueue(entry)
            return .queuedForLater(reason)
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
