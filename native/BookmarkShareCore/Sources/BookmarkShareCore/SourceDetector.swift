import Foundation

/// Swift mirror of `packages/bookmarks_domain/lib/src/source_detector.dart`.
/// Returns the `BookmarkSource` enum name stored in Firestore.
public enum SourceDetector {
    public static func fromHost(_ host: String) -> String {
        let h = host.lowercased()
        if isOrSub(h, "youtube.com") || h == "youtu.be" { return "youtube" }
        if isOrSub(h, "reddit.com") || h == "redd.it" { return "reddit" }
        if isOrSub(h, "instagram.com") { return "instagram" }
        if isOrSub(h, "substack.com") { return "substack" }
        if isOrSub(h, "x.com") || isOrSub(h, "twitter.com") { return "x" }
        return "web"
    }

    /// Source for a normalised URL (`scheme://host[:port]/...`).
    public static func fromNormalizedUrl(_ normalizedUrl: String) -> String {
        guard let start = normalizedUrl.range(of: "://")?.upperBound else { return "web" }
        let authority = normalizedUrl[start...].prefix { $0 != "/" && $0 != "?" }
        let host = authority.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
        return fromHost(host)
    }

    private static func isOrSub(_ host: String, _ domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }
}
