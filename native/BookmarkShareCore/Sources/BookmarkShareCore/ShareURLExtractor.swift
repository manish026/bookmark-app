import Foundation

/// One item handed to a share extension, already loaded from NSItemProvider.
public enum SharedItem: Equatable {
    case url(URL)
    case text(String)
}

/// Pulls the first http(s) URL out of share-sheet payloads.
public enum ShareURLExtractor {
    private static let pattern = try! NSRegularExpression(
        pattern: #"https?://[^\s<>"]+"#,
        options: [.caseInsensitive]
    )
    private static let trailingPunctuation = CharacterSet(charactersIn: ".,;:!?'\")]}")

    /// First http(s) URL in `text`, with trailing sentence punctuation removed.
    public static func firstURL(in text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = pattern.firstMatch(in: text, range: range),
              let r = Range(match.range, in: text) else { return nil }
        var candidate = String(text[r])
        while let last = candidate.unicodeScalars.last, trailingPunctuation.contains(last) {
            // Keep a closing paren that balances one inside the URL, e.g. Wikipedia titles.
            if last == ")" && candidate.filter({ $0 == "(" }).count >= candidate.filter({ $0 == ")" }).count {
                break
            }
            candidate.unicodeScalars.removeLast()
        }
        let afterScheme = candidate.range(of: "://").map { candidate[$0.upperBound...] } ?? ""
        return afterScheme.isEmpty ? nil : candidate
    }

    /// First http(s) URL across items, in the order the host app provided them.
    public static func firstURL(from items: [SharedItem]) -> String? {
        for item in items {
            switch item {
            case .url(let url):
                if let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                    return url.absoluteString
                }
            case .text(let text):
                if let found = firstURL(in: text) { return found }
            }
        }
        return nil
    }
}
