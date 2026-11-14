@testable import BookmarkShareCore
import XCTest

final class FirestoreRestClientTests: XCTestCase {
    private let bookmark = NewSharedBookmark(
        id: "abc123",
        url: "https://youtu.be/x?si=1",
        normalizedUrl: "https://youtu.be/x",
        source: "youtube"
    )

    func testBuildsCommitRequestWithPreconditionAndSchemaFields() throws {
        let client = FirestoreRestClient(projectId: "demo-proj", transport: FakeTransport(.status(200, "{}")))
        let request = try client.makeCreateRequest(uid: "user1", idToken: "tok", bookmark: bookmark)

        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(
            request.url?.absoluteString,
            "https://firestore.googleapis.com/v1/projects/demo-proj/databases/(default)/documents:commit"
        )
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let writes = try XCTUnwrap(body["writes"] as? [[String: Any]])
        XCTAssertEqual(writes.count, 1)
        let write = writes[0]
        XCTAssertEqual(write["currentDocument"] as? [String: Bool], ["exists": false])

        let update = try XCTUnwrap(write["update"] as? [String: Any])
        XCTAssertEqual(
            update["name"] as? String,
            "projects/demo-proj/databases/(default)/documents/users/user1/bookmarks/abc123"
        )
        let fields = try XCTUnwrap(update["fields"] as? [String: [String: String]])
        XCTAssertEqual(fields, [
            "url": ["stringValue": "https://youtu.be/x?si=1"],
            "normalizedUrl": ["stringValue": "https://youtu.be/x"],
            "source": ["stringValue": "youtube"],
            "metadataStatus": ["stringValue": "pending"],
            "metadataAttempts": ["integerValue": "0"],
            "status": ["stringValue": "unread"],
            "savedFrom": ["stringValue": "share"],
            "schemaVersion": ["integerValue": "1"],
        ])
        let transforms = try XCTUnwrap(write["updateTransforms"] as? [[String: String]])
        XCTAssertEqual(transforms, [
            ["fieldPath": "createdAt", "setToServerValue": "REQUEST_TIME"],
            ["fieldPath": "updatedAt", "setToServerValue": "REQUEST_TIME"],
        ])
    }

    func testCustomDatabaseId() throws {
        let client = FirestoreRestClient(projectId: "p", databaseId: "other", transport: FakeTransport(.status(200, "{}")))
        XCTAssertEqual(client.documentName(uid: "u", id: "i"), "projects/p/databases/other/documents/users/u/bookmarks/i")
    }

    func testCreated() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let client = FirestoreRestClient(projectId: "p", transport: transport)
        let outcome = try await client.createIfAbsent(uid: "u", idToken: "t", bookmark: bookmark)
        XCTAssertEqual(outcome, .created)
        XCTAssertEqual(transport.requests.count, 1)
    }

    func testAlreadyExistsIsSuccessViaStatusCode() async throws {
        let client = FirestoreRestClient(projectId: "p", transport: FakeTransport(.status(409, "")))
        let outcome = try await client.createIfAbsent(uid: "u", idToken: "t", bookmark: bookmark)
        XCTAssertEqual(outcome, .alreadyExisted)
    }

    func testPreconditionFailed412IsSuccess() async throws {
        // FIRESTORE_SCHEMA.md: HTTP 409/412 on the exists=false precondition means it already exists.
        let client = FirestoreRestClient(projectId: "p", transport: FakeTransport(.status(412, "")))
        let outcome = try await client.createIfAbsent(uid: "u", idToken: "t", bookmark: bookmark)
        XCTAssertEqual(outcome, .alreadyExisted)
    }

    func testAlreadyExistsIsSuccessViaErrorStatus() async throws {
        let body = #"{"error":{"code":409,"message":"Document already exists","status":"ALREADY_EXISTS"}}"#
        let client = FirestoreRestClient(projectId: "p", transport: FakeTransport(.status(400, body)))
        let outcome = try await client.createIfAbsent(uid: "u", idToken: "t", bookmark: bookmark)
        XCTAssertEqual(outcome, .alreadyExisted)
    }

    func testHttpErrorThrows() async {
        let body = #"{"error":{"code":403,"status":"PERMISSION_DENIED"}}"#
        let client = FirestoreRestClient(projectId: "p", transport: FakeTransport(.status(403, body)))
        do {
            _ = try await client.createIfAbsent(uid: "u", idToken: "t", bookmark: bookmark)
            XCTFail("expected throw")
        } catch {
            XCTAssertEqual(error as? FirestoreRestError, .http(status: 403, body: body))
        }
    }
}

final class InboxStoreTests: XCTestCase {
    func testEnqueueThenDrainReturnsInOrderAndEmpties() throws {
        let store = InboxStore(directory: try makeTempDirectory())
        XCTAssertEqual(try store.drain(), [])
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: "u1"))
        try store.enqueue(InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil))
        XCTAssertEqual(try store.drain(), [
            InboxEntry(url: "https://a.example/", queuedAt: 1, uid: "u1"),
            InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil),
        ])
        XCTAssertEqual(try store.drain(), [])
    }

    func testDrainOnMissingDirectoryReturnsEmptyWithoutCreatingIt() throws {
        let dir = try makeTempDirectory().appendingPathComponent("never-created", isDirectory: true)
        XCTAssertEqual(try InboxStore(directory: dir).drain(), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path))
    }

    func testCreatesMissingDirectory() throws {
        let dir = try makeTempDirectory().appendingPathComponent("nested/inbox", isDirectory: true)
        let store = InboxStore(directory: dir)
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent(InboxStore.fileName).path))
    }

    func testSecondInstanceOnSameDirectorySeesEntries() throws {
        let dir = try makeTempDirectory()
        try InboxStore(directory: dir).enqueue(InboxEntry(url: "https://a.example/", queuedAt: 5, uid: "u"))
        XCTAssertEqual(try InboxStore(directory: dir).drain().map(\.url), ["https://a.example/"])
    }

    func testMalformedLinesAreSkipped() throws {
        let dir = try makeTempDirectory()
        let store = InboxStore(directory: dir)
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil))
        let handle = try FileHandle(forWritingTo: dir.appendingPathComponent(InboxStore.fileName))
        handle.seekToEndOfFile()
        handle.write(Data("not json\n".utf8))
        try handle.close()
        try store.enqueue(InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil))
        XCTAssertEqual(try store.drain().map(\.url), ["https://a.example/", "https://b.example/"])
    }

    func testConcurrentEnqueuesAreNotLost() throws {
        let store = InboxStore(directory: try makeTempDirectory())
        DispatchQueue.concurrentPerform(iterations: 50) { i in
            try? store.enqueue(InboxEntry(url: "https://e.example/\(i)", queuedAt: Int64(i), uid: nil))
        }
        XCTAssertEqual(Set(try store.drain().map(\.queuedAt)), Set((0..<50).map(Int64.init)))
    }

    func testChannelMap() {
        let withUid = InboxEntry(url: "https://a/", queuedAt: 1_700_000_000_000, uid: "u").channelMap
        XCTAssertEqual(withUid["url"] as? String, "https://a/")
        XCTAssertEqual(withUid["queuedAt"] as? Int64, 1_700_000_000_000)
        XCTAssertEqual(withUid["uid"] as? String, "u")
        let noUid = InboxEntry(url: "https://a/", queuedAt: 1, uid: nil).channelMap
        XCTAssertNil(noUid["uid"])
        XCTAssertEqual(noUid.count, 2)
    }
}

final class ShareSaveCoordinatorTests: XCTestCase {
    private let session = AuthSession(uid: "user1", idToken: "tok")
    private let fixedNow = Date(timeIntervalSince1970: 1_700_000_000.5)

    private func make(
        tokens: FakeTokenProvider,
        transport: FakeTransport? = FakeTransport(.status(200, "{}")),
        withInbox: Bool = true,
        tokenTimeout: TimeInterval = 8
    ) throws -> (ShareSaveCoordinator, InboxStore) {
        let inbox = InboxStore(directory: try makeTempDirectory())
        let client = transport.map { FirestoreRestClient(projectId: "p", transport: $0) }
        let now = fixedNow
        let coordinator = ShareSaveCoordinator(
            tokenProvider: tokens,
            client: client,
            inbox: withInbox ? inbox : nil,
            tokenTimeout: tokenTimeout,
            now: { now }
        )
        return (coordinator, inbox)
    }

    func testSavedWritesNormalizedDocument() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: transport)
        let raw = "https://www.youtube.com/watch?v=dQw4w9WgXcQ&feature=share"
        let result = await coordinator.save(rawURL: raw)
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(try inbox.drain(), [])

        let body = try XCTUnwrap(transport.requests.first?.httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let update = try XCTUnwrap(((json["writes"] as? [[String: Any]])?.first)?["update"] as? [String: Any])
        XCTAssertEqual(
            update["name"] as? String,
            "projects/p/databases/(default)/documents/users/user1/bookmarks/0424974c68530290458c8d58674e2637f65abc127057957d7b3acbd24c208f93"
        )
        let fields = try XCTUnwrap(update["fields"] as? [String: [String: String]])
        XCTAssertEqual(fields["url"], ["stringValue": raw])
        XCTAssertEqual(fields["normalizedUrl"], ["stringValue": "https://www.youtube.com/watch?v=dQw4w9WgXcQ"])
        XCTAssertEqual(fields["source"], ["stringValue": "youtube"])
    }

    func testDuplicateCountsAsSaved() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: FakeTransport(.status(409, "")))
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(try inbox.drain(), [])
    }

    func testInvalidURLNeitherWritesNorQueues() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: transport)
        let result = await coordinator.save(rawURL: "ftp://example.com/file")
        XCTAssertEqual(result, .invalid)
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(try inbox.drain(), [])
    }

    func testSignedOutQueuesWithoutUid() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedOut), transport: transport)
        let result = await coordinator.save(rawURL: "  https://example.com/a  ")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(try inbox.drain(), [InboxEntry(url: "https://example.com/a", queuedAt: 1_700_000_000_500, uid: nil)])
    }

    func testTokenFailureQueuesWithStoredUid() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .throwing(storedUid: "user1")))
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.offline))
        XCTAssertEqual(try inbox.drain().map(\.uid), ["user1"])
    }

    func testTokenTimeoutQueues() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .hanging(storedUid: "user1")), tokenTimeout: 0.2)
        let started = Date()
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        XCTAssertEqual(result, .savedLocally(.offline))
        XCTAssertEqual(try inbox.drain().map(\.uid), ["user1"])
    }

    func testOfflineWriteQueuesWithUid() async throws {
        let (coordinator, inbox) = try make(
            tokens: .init(mode: .signedIn(session)),
            transport: FakeTransport(.error(URLError(.notConnectedToInternet)))
        )
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.offline))
        XCTAssertEqual(try inbox.drain(), [InboxEntry(url: "https://example.com/a", queuedAt: 1_700_000_000_500, uid: "user1")])
    }

    func testHttp5xxQueuesAsWriteFailed() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: FakeTransport(.status(500, "boom")))
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.writeFailed))
        XCTAssertEqual(try inbox.drain().map(\.uid), ["user1"])
    }

    func testHttp4xxQueuesAsWriteFailed() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: FakeTransport(.status(403, "denied")))
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.writeFailed))
        XCTAssertEqual(try inbox.drain().map(\.uid), ["user1"])
    }

    func testNoCurrentUserErrorIsGuestWithoutUid() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let (coordinator, inbox) = try make(tokens: .init(mode: .noCurrentUser), transport: transport)
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(try inbox.drain().map(\.uid), [nil])
    }

    func testMissingConfigurationAndNoSessionIsGuestWithoutUid() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedOut), transport: nil)
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertEqual(try inbox.drain().map(\.uid), [nil])
    }

    func testGuestSaveDoesNotNeedNetwork() async throws {
        let transport = FakeTransport(.error(URLError(.notConnectedToInternet)))
        let (coordinator, _) = try make(tokens: .init(mode: .signedOut), transport: transport)
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertTrue(transport.requests.isEmpty)
    }

    func testOnlySilentOutcomesSkipSyncCopy() {
        XCTAssertTrue(ShareSaveResult.saved.isSilentSuccess)
        XCTAssertTrue(ShareSaveResult.savedLocally(.guest).isSilentSuccess)
        XCTAssertFalse(ShareSaveResult.savedLocally(.offline).isSilentSuccess)
        XCTAssertFalse(ShareSaveResult.savedLocally(.writeFailed).isSilentSuccess)
        XCTAssertFalse(ShareSaveResult.invalid.isSilentSuccess)
    }

    func testGuestInboxJsonShapeOmitsOrNullsUidAndStaysDecodable() throws {
        let dir = try makeTempDirectory()
        try InboxStore(directory: dir).enqueue(InboxEntry(url: "https://a/", queuedAt: 7, uid: nil))
        let line = try String(contentsOf: dir.appendingPathComponent(InboxStore.fileName), encoding: .utf8)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        XCTAssertEqual(json["url"] as? String, "https://a/")
        XCTAssertEqual(json["queuedAt"] as? Int, 7)
        XCTAssertNil(json["uid"])
        // Older files that carried no uid key must still drain.
        let legacy = Data("{\"url\":\"https://old/\",\"queuedAt\":1}\n".utf8)
        try legacy.write(to: dir.appendingPathComponent(InboxStore.fileName))
        XCTAssertEqual(try InboxStore(directory: dir).drain(), [InboxEntry(url: "https://old/", queuedAt: 1, uid: nil)])
    }

    func testMissingFirebaseConfigQueues() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: nil)
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertEqual(try inbox.drain().map(\.uid), ["user1"])
    }

    func testFailsWhenWriteAndInboxBothUnavailable() async throws {
        let (coordinator, _) = try make(
            tokens: .init(mode: .signedIn(session)),
            transport: FakeTransport(.status(500, "")),
            withInbox: false
        )
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .failed)
    }

    func testWithTimeoutReturnsValue() async throws {
        let value = try await withTimeout(1) { 42 }
        XCTAssertEqual(value, 42)
    }
}
