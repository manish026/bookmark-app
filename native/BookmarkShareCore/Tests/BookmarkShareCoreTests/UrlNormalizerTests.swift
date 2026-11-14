import BookmarkShareCore
import XCTest

/// Runs the shared fixture that the Dart `UrlNormalizer` tests also run.
final class UrlNormalizerTests: XCTestCase {
    private struct FixtureCase: Decodable {
        let input: String
        let expected: String?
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
            XCTAssertEqual(UrlNormalizer.normalize(c.input), c.expected, "input: \(c.input.debugDescription)")
        }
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
