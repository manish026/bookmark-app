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
        XCTAssertEqual(try drainAll(store), [])
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: "u1"))
        try store.enqueue(InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil))
        XCTAssertEqual(try drainAll(store), [
            InboxEntry(url: "https://a.example/", queuedAt: 1, uid: "u1"),
            InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil),
        ])
        XCTAssertEqual(try drainAll(store), [])
    }

    func testDrainOnMissingDirectoryReturnsEmptyWithoutCreatingIt() throws {
        let dir = try makeTempDirectory().appendingPathComponent("never-created", isDirectory: true)
        XCTAssertEqual(try drainAll(InboxStore(directory: dir)), [])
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
        XCTAssertEqual(try drainAll(InboxStore(directory: dir)).map(\.url), ["https://a.example/"])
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
        XCTAssertEqual(try drainAll(store).map(\.url), ["https://a.example/", "https://b.example/"])
    }

    func testConcurrentEnqueuesAreNotLost() throws {
        let store = InboxStore(directory: try makeTempDirectory())
        DispatchQueue.concurrentPerform(iterations: 50) { i in
            try? store.enqueue(InboxEntry(url: "https://e.example/\(i)", queuedAt: Int64(i), uid: nil))
        }
        XCTAssertEqual(Set(try drainAll(store).map(\.queuedAt)), Set((0..<50).map(Int64.init)))
    }

    func testDrainBeginCommitHappyPath() throws {
        let dir = try makeTempDirectory()
        let store = InboxStore(directory: dir)
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: "u1"))
        try store.enqueue(InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil))
        let batch = try store.drainBegin()
        XCTAssertEqual(batch.entries.map(\.url), ["https://a.example/", "https://b.example/"])
        XCTAssertNotNil(UUID(uuidString: batch.token))
        // Moved, not deleted: the processing file holds them until commit.
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent(InboxStore.fileName).path))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: dir.appendingPathComponent(InboxStore.processingPrefix + batch.token).path))
        try store.drainCommit(token: batch.token)
        XCTAssertEqual(processingFiles(dir), [])
        XCTAssertEqual(try store.drainBegin().entries, [])
    }

    func testCrashBetweenBeginAndCommitReDelivers() throws {
        let dir = try makeTempDirectory()
        try InboxStore(directory: dir).enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil))
        let first = try InboxStore(directory: dir).drainBegin()
        XCTAssertEqual(first.entries.map(\.url), ["https://a.example/"])
        // App killed: no commit. A new item arrives meanwhile.
        try InboxStore(directory: dir).enqueue(InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil))
        let second = try InboxStore(directory: dir).drainBegin()
        XCTAssertNotEqual(second.token, first.token)
        XCTAssertEqual(second.entries.map(\.url), ["https://a.example/", "https://b.example/"])
        // The second token covers everything; the stale first token is harmless.
        try InboxStore(directory: dir).drainCommit(token: second.token)
        try InboxStore(directory: dir).drainCommit(token: first.token)
        XCTAssertEqual(try InboxStore(directory: dir).drainBegin().entries, [])
        XCTAssertEqual(processingFiles(dir), [])
    }

    func testCommitIsIdempotentAndUnknownTokenSucceeds() throws {
        let dir = try makeTempDirectory()
        let store = InboxStore(directory: dir)
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil))
        let batch = try store.drainBegin()
        try store.drainCommit(token: batch.token)
        try store.drainCommit(token: batch.token)
        try store.drainCommit(token: UUID().uuidString)
        try InboxStore(directory: dir.appendingPathComponent("missing")).drainCommit(token: UUID().uuidString)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("missing").path))
    }

    func testCommitRejectsPathLikeTokensWithoutDeleting() throws {
        let dir = try makeTempDirectory()
        let store = InboxStore(directory: dir)
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil))
        let victim = dir.appendingPathComponent("inbox.processing-x")
        try Data("keep".utf8).write(to: victim)
        try store.drainCommit(token: "x")
        try store.drainCommit(token: "../\(InboxStore.fileName)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: victim.path))
        XCTAssertEqual(try store.drainBegin().entries.map(\.url), ["https://a.example/"])
    }

    func testEnqueueDuringOpenDrainIsKeptForNextBatch() throws {
        let store = InboxStore(directory: try makeTempDirectory())
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil))
        let batch = try store.drainBegin()
        try store.enqueue(InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil))
        try store.drainCommit(token: batch.token)
        XCTAssertEqual(try drainAll(store).map(\.url), ["https://b.example/"])
    }

    func testConcurrentEnqueueDuringDrainLosesNothingAndDuplicatesNothing() throws {
        // One drainer (the app) running begin/commit cycles while the share
        // extension enqueues from other threads.
        let store = InboxStore(directory: try makeTempDirectory())
        let lock = NSLock()
        var seen: [Int64] = []
        DispatchQueue.concurrentPerform(iterations: 61) { i in
            if i == 0 {
                for _ in 0..<30 {
                    if let entries = try? drainAll(store) {
                        lock.lock(); seen += entries.map(\.queuedAt); lock.unlock()
                    }
                }
            } else {
                try? store.enqueue(InboxEntry(url: "https://e.example/\(i)", queuedAt: Int64(i), uid: nil))
            }
        }
        seen += try drainAll(store).map(\.queuedAt)
        XCTAssertEqual(seen.sorted(), (1...60).map(Int64.init))
    }

    func testOverlappingBeginsReDeliverUncommittedBatch() throws {
        // A second begin before the first commit (app restarted mid-drain)
        // re-includes the first batch; committing the newer token clears all.
        let store = InboxStore(directory: try makeTempDirectory())
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil))
        let first = try store.drainBegin()
        let second = try store.drainBegin()
        XCTAssertEqual(first.entries.map(\.url), ["https://a.example/"])
        XCTAssertEqual(second.entries.map(\.url), ["https://a.example/"])
        try store.drainCommit(token: second.token)
        XCTAssertEqual(try store.drainBegin().entries, [])
    }

    func testRemoveDeletesOnlyMatchingPendingEntryAndKeepsOtherLines() throws {
        let dir = try makeTempDirectory()
        let store = InboxStore(directory: dir)
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil, id: "A"))
        let handle = try FileHandle(forWritingTo: dir.appendingPathComponent(InboxStore.fileName))
        handle.seekToEndOfFile()
        handle.write(Data("not json\n".utf8))
        try handle.close()
        try store.enqueue(InboxEntry(url: "https://b.example/", queuedAt: 2, uid: nil, id: "B"))
        try store.enqueue(InboxEntry(url: "https://c.example/", queuedAt: 3, uid: nil))
        try store.remove(id: "B")
        try store.remove(id: "missing")
        let raw = try String(contentsOf: dir.appendingPathComponent(InboxStore.fileName), encoding: .utf8)
        XCTAssertTrue(raw.contains("not json\n"))
        XCTAssertEqual(try drainAll(store).map(\.url), ["https://a.example/", "https://c.example/"])
    }

    func testRemoveAfterDrainBeganIsNoOp() throws {
        let store = InboxStore(directory: try makeTempDirectory())
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 1, uid: nil, id: "A"))
        let batch = try store.drainBegin()
        try store.remove(id: "A")
        XCTAssertEqual(batch.entries.map(\.id), ["A"])
        // Already handed to Dart: it stays deliverable until commit.
        let again = try store.drainBegin()
        XCTAssertEqual(again.entries.map(\.id), ["A"])
        try store.drainCommit(token: again.token)
    }

    func testBatchChannelMapShape() throws {
        let store = InboxStore(directory: try makeTempDirectory())
        try store.enqueue(InboxEntry(url: "https://a.example/", queuedAt: 7, uid: "u", id: "X"))
        let batch = try store.drainBegin()
        let map = batch.channelMap
        XCTAssertEqual(map["token"] as? String, batch.token)
        let items = try XCTUnwrap(map["items"] as? [[String: Any]])
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(Set(items[0].keys), ["url", "queuedAt", "uid"])
        let empty = try InboxStore(directory: try makeTempDirectory()).drainBegin().channelMap
        XCTAssertEqual((empty["items"] as? [[String: Any]])?.count, 0)
        XCTAssertNotNil(empty["token"] as? String)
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
            now: { now },
            makeEntryId: { "entry-1" }
        )
        return (coordinator, inbox)
    }

    func testSavedWritesNormalizedDocument() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: transport)
        let raw = "https://www.youtube.com/watch?v=dQw4w9WgXcQ&feature=share"
        let result = await coordinator.save(rawURL: raw)
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(try drainAll(inbox), [])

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
        XCTAssertEqual(try drainAll(inbox), [])
    }

    func testInvalidURLNeitherWritesNorQueues() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: transport)
        let result = await coordinator.save(rawURL: "ftp://example.com/file")
        XCTAssertEqual(result, .invalid)
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(try drainAll(inbox), [])
    }

    func testSignedOutQueuesWithoutUid() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedOut), transport: transport)
        let result = await coordinator.save(rawURL: "  https://example.com/a  ")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(try drainAll(inbox), [InboxEntry(url: "https://example.com/a", queuedAt: 1_700_000_000_500, uid: nil, id: "entry-1")])
    }

    func testTokenFailureQueuesWithStoredUid() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .throwing(storedUid: "user1")))
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.offline))
        XCTAssertEqual(try drainAll(inbox).map(\.uid), ["user1"])
    }

    func testTokenTimeoutQueues() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .hanging(storedUid: "user1")), tokenTimeout: 0.2)
        let started = Date()
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        XCTAssertEqual(result, .savedLocally(.offline))
        XCTAssertEqual(try drainAll(inbox).map(\.uid), ["user1"])
    }

    func testOfflineWriteQueuesWithUid() async throws {
        let (coordinator, inbox) = try make(
            tokens: .init(mode: .signedIn(session)),
            transport: FakeTransport(.error(URLError(.notConnectedToInternet)))
        )
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.offline))
        XCTAssertEqual(try drainAll(inbox), [InboxEntry(url: "https://example.com/a", queuedAt: 1_700_000_000_500, uid: "user1", id: "entry-1")])
    }

    func testHttp5xxQueuesAsWriteFailed() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: FakeTransport(.status(500, "boom")))
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.writeFailed))
        XCTAssertEqual(try drainAll(inbox).map(\.uid), ["user1"])
    }

    func testHttp4xxQueuesAsWriteFailed() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: FakeTransport(.status(403, "denied")))
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.writeFailed))
        XCTAssertEqual(try drainAll(inbox).map(\.uid), ["user1"])
    }

    func testNoCurrentUserErrorIsGuestWithoutUid() async throws {
        let transport = FakeTransport(.status(200, "{}"))
        let (coordinator, inbox) = try make(tokens: .init(mode: .noCurrentUser), transport: transport)
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(try drainAll(inbox).map(\.uid), [nil])
    }

    func testMissingConfigurationAndNoSessionIsGuestWithoutUid() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedOut), transport: nil)
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertEqual(try drainAll(inbox).map(\.uid), [nil])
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
        XCTAssertEqual(try drainAll(InboxStore(directory: dir)), [InboxEntry(url: "https://old/", queuedAt: 1, uid: nil)])
    }

    func testMissingFirebaseConfigQueues() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)), transport: nil)
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .savedLocally(.guest))
        XCTAssertEqual(try drainAll(inbox).map(\.uid), ["user1"])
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

    func testInboxEntryIsWrittenBeforeTheTokenFetch() async throws {
        let dir = try makeTempDirectory()
        let inbox = InboxStore(directory: dir)
        let seen = Box<[InboxEntry]>([])
        let tokens = FakeTokenProvider(mode: .signedIn(session)) { seen.value = (try? peek(dir)) ?? [] }
        let coordinator = ShareSaveCoordinator(
            tokenProvider: tokens, client: FirestoreRestClient(projectId: "p", transport: FakeTransport(.status(200, "{}"))),
            inbox: inbox, now: { Date(timeIntervalSince1970: 1) }, makeEntryId: { "E" }
        )
        _ = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(seen.value, [InboxEntry(url: "https://example.com/a", queuedAt: 1000, uid: "user1", id: "E")])
    }

    func testExtensionKilledBeforeNetworkLeavesEntry() async throws {
        // Snapshot taken when the request goes out, i.e. the moment the
        // extension could be killed mid-network: the entry is already durable.
        let dir = try makeTempDirectory()
        let transport = FakeTransport(.status(200, "{}"))
        let snapshot = Box<[InboxEntry]>([])
        transport.onSend = { snapshot.value = (try? peek(dir)) ?? [] }
        let coordinator = ShareSaveCoordinator(
            tokenProvider: FakeTokenProvider(mode: .signedIn(session)),
            client: FirestoreRestClient(projectId: "p", transport: transport),
            inbox: InboxStore(directory: dir), now: { Date(timeIntervalSince1970: 2) }, makeEntryId: { "K" }
        )
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(snapshot.value.map(\.id), ["K"])
        XCTAssertEqual(snapshot.value.map(\.uid), ["user1"])
    }

    func testWriteSuccessRemovesOnlyItsOwnEntry() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedIn(session)))
        try inbox.enqueue(InboxEntry(url: "https://other.example/", queuedAt: 1, uid: "user1", id: "other"))
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .saved)
        XCTAssertEqual(try drainAll(inbox).map(\.id), ["other"])
    }

    func testDrainDuringWriteDeliversDuplicateThatIsHarmless() async throws {
        let dir = try makeTempDirectory()
        let inbox = InboxStore(directory: dir)
        let transport = FakeTransport(.status(200, "{}"))
        let begun = Box<InboxBatch?>(nil)
        transport.onSend = { begun.value = try? inbox.drainBegin() }
        let coordinator = ShareSaveCoordinator(
            tokenProvider: FakeTokenProvider(mode: .signedIn(session)),
            client: FirestoreRestClient(projectId: "p", transport: transport),
            inbox: inbox, now: { Date(timeIntervalSince1970: 3) }, makeEntryId: { "D" }
        )
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .saved)
        // The app drained the entry while the write was in flight; removal
        // after success is then a no-op and the app re-saves the same doc id.
        let batch = try XCTUnwrap(begun.value)
        XCTAssertEqual(batch.entries.map(\.url), ["https://example.com/a"])
        try inbox.drainCommit(token: batch.token)
        XCTAssertEqual(try drainAll(inbox), [])
        XCTAssertEqual(UrlNormalizer.normalize(batch.entries[0].url), "https://example.com/a")
    }

    func testInboxUnavailableButWriteSucceedsIsSaved() async throws {
        let (coordinator, _) = try make(tokens: .init(mode: .signedIn(session)), withInbox: false)
        let result = await coordinator.save(rawURL: "https://example.com/a")
        XCTAssertEqual(result, .saved)
    }

    func testStoredUrlUsesNormalizerTrimSet() async throws {
        let (coordinator, inbox) = try make(tokens: .init(mode: .signedOut))
        _ = await coordinator.save(rawURL: "\u{FEFF} https://example.com/a\u{3000}")
        XCTAssertEqual(try drainAll(inbox).map(\.url), ["https://example.com/a"])
    }

    func testWithTimeoutReturnsValue() async throws {
        let value = try await withTimeout(1) { 42 }
        XCTAssertEqual(value, 42)
    }
}

/// Begin + commit in one go, for tests that only care about contents.
func drainAll(_ store: InboxStore) throws -> [InboxEntry] {
    let batch = try store.drainBegin()
    try store.drainCommit(token: batch.token)
    return batch.entries
}

/// Reads the pending inbox file without draining it.
func peek(_ dir: URL) throws -> [InboxEntry] {
    let data = try Data(contentsOf: dir.appendingPathComponent(InboxStore.fileName))
    return data.split(separator: 0x0A).compactMap { try? JSONDecoder().decode(InboxEntry.self, from: Data($0)) }
}

func processingFiles(_ dir: URL) -> [String] {
    ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
        .filter { $0.hasPrefix(InboxStore.processingPrefix) }
}

final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
