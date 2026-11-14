@testable import BookmarkShareCore
import XCTest

/// Writes the exact requests `FirestoreRestClient` builds for a set of
/// bookmarks into `Tests/Fixtures/generated/rest_requests.json`. The Node
/// test `firebase/test/rest_contract.test.js` replays them against the
/// Firestore + Auth emulators, so the client is checked against the real rules.
final class RestContractFixtureTests: XCTestCase {
    static let uidPlaceholder = "UID_PLACEHOLDER"
    static let tokenPlaceholder = "TOKEN_PLACEHOLDER"

    private struct Case {
        let name: String
        let rawUrl: String
    }

    private var cases: [Case] {
        let longPrefix = "https://example.com/long/"
        let longUrl = longPrefix + String(repeating: "a", count: 2048 - longPrefix.count)
        return [
            Case(name: "normal", rawUrl: "https://example.com/articles/1?b=2&a=1"),
            Case(name: "youtube", rawUrl: "https://youtu.be/dQw4w9WgXcQ?si=abc"),
            Case(name: "reddit", rawUrl: "https://www.reddit.com/r/swift/comments/abc/title/"),
            Case(name: "instagram", rawUrl: "https://www.instagram.com/p/XYZ/?igsh=1"),
            Case(name: "substack", rawUrl: "https://someone.substack.com/p/post"),
            Case(name: "x", rawUrl: "https://x.com/user/status/123?s=20"),
            Case(name: "web", rawUrl: "https://example.org/Path/é?utm_source=a"),
            Case(name: "longUrl", rawUrl: longUrl),
            // Same normalised URL as "normal" => same document id.
            Case(name: "duplicate", rawUrl: "https://Example.com/articles/1/?a=1&b=2&utm_campaign=z"),
            // Mixed-case scheme: normalises fine, but rules' `matches('https://.*')` is case-sensitive.
            Case(name: "upperScheme", rawUrl: "HTTPS://example.com/upper"),
        ]
    }

    func testGenerateRestRequestFixture() throws {
        let baseURL = URL(string: "http://127.0.0.1:8080/v1")!
        let client = FirestoreRestClient(
            projectId: "demo-bookmark",
            transport: FakeTransport(.status(200, "{}")),
            baseURL: baseURL
        )
        var out: [[String: Any]] = []
        for c in cases {
            let normalized = try XCTUnwrap(UrlNormalizer.normalize(c.rawUrl), c.name)
            let id = BookmarkId.sha256Hex(normalized)
            let bookmark = NewSharedBookmark(
                id: id,
                url: c.rawUrl.trimmingCharacters(in: .whitespacesAndNewlines),
                normalizedUrl: normalized,
                source: SourceDetector.fromNormalizedUrl(normalized)
            )
            let request = try client.makeCreateRequest(
                uid: Self.uidPlaceholder,
                idToken: Self.tokenPlaceholder,
                bookmark: bookmark
            )
            out.append([
                "name": c.name,
                "rawUrl": c.rawUrl,
                "id": id,
                "normalizedUrl": normalized,
                "source": bookmark.source,
                "method": request.httpMethod ?? "",
                "url": request.url?.absoluteString ?? "",
                "headers": request.allHTTPHeaderFields ?? [:],
                "body": String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self),
            ])
        }
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/generated", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let data = try JSONSerialization.data(
            withJSONObject: ["uidPlaceholder": Self.uidPlaceholder, "tokenPlaceholder": Self.tokenPlaceholder, "cases": out],
            options: [.sortedKeys, .prettyPrinted]
        )
        try data.write(to: dir.appendingPathComponent("rest_requests.json"))
        XCTAssertEqual(out.count, cases.count)
    }
}
