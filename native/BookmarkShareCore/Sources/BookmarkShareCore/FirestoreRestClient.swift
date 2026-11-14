import Foundation

/// Sends one HTTP request. Abstracted so the REST client is testable.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

/// Production transport backed by an ephemeral URLSession with short timeouts
/// (share extensions are short-lived).
public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(timeout: TimeInterval = 10) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// The fields the share extension writes. Mirrors `BookmarkMapper.toMap` in
/// `packages/bookmarks_data` (null optionals omitted, no `id` field).
public struct NewSharedBookmark: Equatable, Sendable {
    public let id: String
    public let url: String
    public let normalizedUrl: String
    public let source: String

    public init(id: String, url: String, normalizedUrl: String, source: String) {
        self.id = id
        self.url = url
        self.normalizedUrl = normalizedUrl
        self.source = source
    }
}

public enum FirestoreWriteOutcome: Equatable, Sendable {
    /// The document was created.
    case created
    /// A document with this id already existed and was left untouched (dedupe).
    case alreadyExisted
}

public enum FirestoreRestError: Error, Equatable {
    case http(status: Int, body: String)
}

/// Minimal Firestore REST client for `users/{uid}/bookmarks/{id}`.
///
/// Uses `documents:commit` with a `currentDocument.exists = false`
/// precondition so an existing bookmark is never overwritten, and
/// `REQUEST_TIME` transforms so `createdAt`/`updatedAt` are server timestamps.
public struct FirestoreRestClient: Sendable {
    public let projectId: String
    public let databaseId: String
    private let transport: HTTPTransport
    private let baseURL: URL

    public init(
        projectId: String,
        databaseId: String = "(default)",
        transport: HTTPTransport,
        baseURL: URL = URL(string: "https://firestore.googleapis.com/v1")!
    ) {
        self.projectId = projectId
        self.databaseId = databaseId
        self.transport = transport
        self.baseURL = baseURL
    }

    /// Full resource name of the bookmark document.
    public func documentName(uid: String, id: String) -> String {
        "projects/\(projectId)/databases/\(databaseId)/documents/users/\(uid)/bookmarks/\(id)"
    }

    /// Builds the commit request. Exposed for tests.
    public func makeCreateRequest(uid: String, idToken: String, bookmark: NewSharedBookmark) throws -> URLRequest {
        let endpoint = baseURL.appendingPathComponent(
            "projects/\(projectId)/databases/\(databaseId)/documents:commit"
        )
        let fields: [String: Any] = [
            "url": ["stringValue": bookmark.url],
            "normalizedUrl": ["stringValue": bookmark.normalizedUrl],
            "source": ["stringValue": bookmark.source],
            "metadataStatus": ["stringValue": "pending"],
            "metadataAttempts": ["integerValue": "0"],
            "status": ["stringValue": "unread"],
            "savedFrom": ["stringValue": "share"],
            "schemaVersion": ["integerValue": "1"],
        ]
        let write: [String: Any] = [
            "update": [
                "name": documentName(uid: uid, id: bookmark.id),
                "fields": fields,
            ],
            "currentDocument": ["exists": false],
            "updateTransforms": [
                ["fieldPath": "createdAt", "setToServerValue": "REQUEST_TIME"],
                ["fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"],
            ],
        ]
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(idToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(
            withJSONObject: ["writes": [write]],
            options: [.sortedKeys]
        )
        return request
    }

    /// Creates the bookmark unless it already exists. Throws on transport
    /// errors and on any HTTP failure other than "already exists".
    public func createIfAbsent(uid: String, idToken: String, bookmark: NewSharedBookmark) async throws -> FirestoreWriteOutcome {
        let request = try makeCreateRequest(uid: uid, idToken: idToken, bookmark: bookmark)
        let (data, response) = try await transport.send(request)
        if (200..<300).contains(response.statusCode) { return .created }
        if response.statusCode == 409 || response.statusCode == 412 || Self.errorStatus(in: data) == "ALREADY_EXISTS" {
            return .alreadyExisted
        }
        throw FirestoreRestError.http(
            status: response.statusCode,
            body: String(decoding: data, as: UTF8.self)
        )
    }

    private static func errorStatus(in data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let error = json["error"] as? [String: Any] else { return nil }
        return error["status"] as? String
    }
}
