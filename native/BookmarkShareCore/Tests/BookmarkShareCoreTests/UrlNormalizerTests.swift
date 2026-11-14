import BookmarkShareCore
import XCTest

/// Runs the shared fixture that the Dart `UrlNormalizer` tests also run.
final class UrlNormalizerTests: XCTestCase {
    private struct FixtureCase: Decodable {
        let input: String
        let expected: String?
        let id: String?
    }

    static let fixtureURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // BookmarkShareCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // BookmarkShareCore
        .deletingLastPathComponent() // native
        .deletingLastPathComponent() // repo root
        .appendingPathComponent("packages/core/test/fixtures/url_normalization.json")

    func testSharedFixture() throws {
        let data = try Data(contentsOf: Self.fixtureURL)
        let cases = try JSONDecoder().decode([FixtureCase].self, from: data)
        XCTAssertGreaterThan(cases.count, 20, "fixture unexpectedly small")
        for c in cases {
            let actual = UrlNormalizer.normalize(c.input)
            // Compare bytes: Swift String == uses canonical equivalence.
            XCTAssertEqual(actual.map { Array($0.utf8) }, c.expected.map { Array($0.utf8) },
                           "input: \(c.input.debugDescription)")
            if let expected = c.expected {
                XCTAssertEqual(BookmarkId.sha256Hex(expected), c.id, "id of \(expected.debugDescription)")
                XCTAssertEqual(actual.map(BookmarkId.sha256Hex), c.id, "id for input \(c.input.debugDescription)")
            } else {
                XCTAssertNil(c.id, "invalid row must not carry an id: \(c.input.debugDescription)")
            }
        }
    }

    func testSharedFixtureIsIdempotentAndAsciiWithinLimit() throws {
        let cases = try JSONDecoder().decode([FixtureCase].self, from: Data(contentsOf: Self.fixtureURL))
        for case let expected? in cases.map(\.expected) {
            XCTAssertEqual(UrlNormalizer.normalize(expected).map { Array($0.utf8) }, Array(expected.utf8))
            XCTAssertTrue(expected.utf8.allSatisfy { $0 > 0x20 && $0 < 0x7F })
            XCTAssertLessThanOrEqual(expected.utf16.count, UrlNormalizer.maxLength)
        }
    }

    func testNormalisingRawInputTwiceEqualsOnceForEveryFixtureRow() throws {
        let cases = try JSONDecoder().decode([FixtureCase].self, from: Data(contentsOf: Self.fixtureURL))
        for c in cases {
            guard let once = UrlNormalizer.normalize(c.input) else {
                XCTAssertNil(c.expected, c.input.debugDescription)
                continue
            }
            XCTAssertEqual(UrlNormalizer.normalize(once).map { Array($0.utf8) }, Array(once.utf8),
                           "input: \(c.input.debugDescription)")
        }
    }

    func testAllTrailingSlashesGoAndExtraColonsAreInvalid() {
        XCTAssertEqual(UrlNormalizer.normalize("https://a/x//"), "https://a/x")
        XCTAssertEqual(UrlNormalizer.normalize("https://a///"), "https://a/")
        XCTAssertNil(UrlNormalizer.normalize("http://\u{E9}::/x"))
        XCTAssertNil(UrlNormalizer.normalize("https://a:1:2/x"))
    }

    func testLengthLimitCountsUtf16Units() {
        XCTAssertEqual(UrlNormalizer.maxLength, 2048)
        let base = "https://example.com/"
        XCTAssertNotNil(UrlNormalizer.normalize(base + String(repeating: "a", count: 2028)))
        XCTAssertNil(UrlNormalizer.normalize(base + String(repeating: "a", count: 2029)))
        // 1036 scalars but 2050 UTF-16 units: rejected (stricter than code points).
        XCTAssertNil(UrlNormalizer.normalize("https://example.com/a#" + String(repeating: "\u{1F44D}", count: 1014)))
    }

    func testDelimiterFollowedByCombiningMarkIsFound() {
        XCTAssertEqual(UrlNormalizer.normalize("https://example.com/a#\u{301}b"), "https://example.com/a")
        XCTAssertNil(UrlNormalizer.normalize("https://user@\u{301}example.com/"))
    }

    func testHostLowercasingIsAsciiOnly() {
        XCTAssertEqual(UrlNormalizer.normalize("https://\u{130}X.example/"), "https://%C4%B0x.example/")
    }

    func testTrimmedMatchesDartTrimSet() {
        XCTAssertEqual(UrlNormalizer.trimmed("\u{FEFF}\u{3000} https://a.example/\u{A0}\n"), "https://a.example/")
        XCTAssertEqual(UrlNormalizer.trimmed("\u{301}https://a.example/"), "\u{301}https://a.example/")
    }

    func testTrimsByteOrderMarkLikeDart() {
        XCTAssertEqual(UrlNormalizer.normalize("\u{FEFF}https://example.com/a"), "https://example.com/a")
    }

    func testEmptyPortIsDropped() {
        XCTAssertEqual(UrlNormalizer.normalize("https://example.com:/a"), "https://example.com/a")
    }

    func testIPv6LiteralRejected() {
        XCTAssertNil(UrlNormalizer.normalize("https://[::1]/"))
    }
}

final class BookmarkIdTests: XCTestCase {
    func testKnownVectors() {
        XCTAssertEqual(BookmarkId.sha256Hex(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(BookmarkId.sha256Hex("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        // Cross-checked with `printf '%s' URL | shasum -a 256`.
        XCTAssertEqual(
            BookmarkId.sha256Hex("https://www.youtube.com/watch?v=dQw4w9WgXcQ"),
            "0424974c68530290458c8d58674e2637f65abc127057957d7b3acbd24c208f93"
        )
    }
}

final class SourceDetectorTests: XCTestCase {
    /// Same table as packages/bookmarks_domain/test/source_detector_test.dart.
    func testHostTable() {
        let cases: [String: String] = [
            "youtube.com": "youtube", "www.youtube.com": "youtube", "m.youtube.com": "youtube",
            "youtu.be": "youtube", "reddit.com": "reddit", "www.reddit.com": "reddit",
            "old.reddit.com": "reddit", "redd.it": "reddit", "instagram.com": "instagram",
            "www.instagram.com": "instagram", "foo.substack.com": "substack", "substack.com": "substack",
            "x.com": "x", "www.x.com": "x", "twitter.com": "x", "mobile.twitter.com": "x",
            "example.com": "web", "notyoutube.com": "web", "fakex.com": "web",
            "youtube.com.evil.io": "web", "WWW.YouTube.COM": "youtube",
        ]
        for (host, expected) in cases {
            XCTAssertEqual(SourceDetector.fromHost(host), expected, host)
        }
    }

    func testFromNormalizedUrl() {
        XCTAssertEqual(SourceDetector.fromNormalizedUrl("https://youtu.be/abc"), "youtube")
        XCTAssertEqual(SourceDetector.fromNormalizedUrl("https://x.com:8443/a?b=1"), "x")
        XCTAssertEqual(SourceDetector.fromNormalizedUrl("https://example.com/?q=youtube.com"), "web")
    }
}

final class ShareURLExtractorTests: XCTestCase {
    func testFirstURLInText() {
        XCTAssertEqual(
            ShareURLExtractor.firstURL(in: "Look at this https://example.com/a?b=1, and http://other.com"),
            "https://example.com/a?b=1"
        )
        XCTAssertEqual(ShareURLExtractor.firstURL(in: "HTTPS://Example.com/x."), "HTTPS://Example.com/x")
        XCTAssertEqual(ShareURLExtractor.firstURL(in: "(see https://example.com/a)"), "https://example.com/a")
        XCTAssertEqual(
            ShareURLExtractor.firstURL(in: "https://en.wikipedia.org/wiki/Dart_(programming_language)"),
            "https://en.wikipedia.org/wiki/Dart_(programming_language)"
        )
    }

    func testNoURL() {
        XCTAssertNil(ShareURLExtractor.firstURL(in: "no links here, example.com"))
        XCTAssertNil(ShareURLExtractor.firstURL(in: "ftp://example.com/file"))
        XCTAssertNil(ShareURLExtractor.firstURL(in: "https://"))
    }

    func testItemsInOrder() {
        let items: [SharedItem] = [
            .url(URL(string: "file:///tmp/a.txt")!),
            .text("hello"),
            .text("read https://b.example/x"),
            .url(URL(string: "https://c.example/")!),
        ]
        XCTAssertEqual(ShareURLExtractor.firstURL(from: items), "https://b.example/x")
        XCTAssertEqual(ShareURLExtractor.firstURL(from: [.url(URL(string: "https://c.example/")!)]), "https://c.example/")
        XCTAssertNil(ShareURLExtractor.firstURL(from: []))
    }
}
