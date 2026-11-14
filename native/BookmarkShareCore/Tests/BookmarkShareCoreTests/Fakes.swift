import BookmarkShareCore
import Foundation

final class FakeTransport: HTTPTransport, @unchecked Sendable {
    enum Reply {
        case status(Int, String)
        case error(Error)
    }

    private let lock = NSLock()
    private let reply: Reply
    private(set) var requests: [URLRequest] = []
    /// Runs when a request is sent, before the reply (inspects side effects).
    var onSend: (() -> Void)?

    init(_ reply: Reply) {
        self.reply = reply
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.lock(); requests.append(request); lock.unlock()
        onSend?()
        switch reply {
        case .status(let code, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        case .error(let error):
            throw error
        }
    }
}

struct NoCurrentUserError: Error {}

struct FakeTokenProvider: TokenProvider {
    enum Mode {
        case signedIn(AuthSession)
        case signedOut
        /// Firebase Auth style failure while no user is stored.
        case noCurrentUser
        case throwing(storedUid: String?)
        case hanging(storedUid: String?)
    }

    let mode: Mode
    /// Runs when `session()` is called, before it answers.
    var onSession: (@Sendable () -> Void)?

    init(mode: Mode, onSession: (@Sendable () -> Void)? = nil) {
        self.mode = mode
        self.onSession = onSession
    }

    func currentUid() -> String? {
        switch mode {
        case .signedIn(let s): return s.uid
        case .signedOut, .noCurrentUser: return nil
        case .throwing(let uid), .hanging(let uid): return uid
        }
    }

    func session() async throws -> AuthSession? {
        onSession?()
        switch mode {
        case .signedIn(let s): return s
        case .signedOut: return nil
        case .noCurrentUser: throw NoCurrentUserError()
        case .throwing: throw URLError(.notConnectedToInternet)
        case .hanging:
            // Ignores cancellation on purpose, like an SDK call might.
            Thread.sleep(forTimeInterval: 3)
            return nil
        }
    }
}

func makeTempDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("BookmarkShareCoreTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}
