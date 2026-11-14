import Foundation

/// Swift mirror of `packages/core/lib/src/url_normalizer.dart`.
///
/// The share extensions must produce byte-identical output to the Dart code,
/// otherwise the SHA-256 document id differs and dedupe breaks.
/// `packages/core/test/fixtures/url_normalization.json` is the shared source
/// of truth and is executed by `UrlNormalizerTests`.
///
/// Rules: trim; scheme must be http or https (case-insensitive) followed by
/// `://`; userinfo and IPv6 literals are rejected; host lowercased; empty path
/// becomes `/`; default ports (80 for http, 443 for https) removed; fragment
/// removed; `utm_*` and `trackingParams` removed (key compared
/// case-insensitively); remaining query segments sorted by key, ties by whole
/// segment, empty segments dropped; exactly one trailing slash on the path is
/// removed unless the path is just `/`; characters below 0x21 and above 0x7E
/// are percent-encoded as UTF-8 with uppercase hex; existing `%XX` escapes are
/// kept verbatim.
public enum UrlNormalizer {
    /// Query parameters removed because they only track the share.
    public static let trackingParams: Set<String> = [
        "fbclid", "gclid", "igshid", "igsh", "mc_cid", "mc_eid",
        "ref", "ref_src", "s", "si", "feature", "spm",
    ]

    /// Returns the normalised URL, or nil when `raw` is not a valid http(s) URL.
    public static func normalize(_ raw: String) -> String? {
        let input = raw.trimmingCharacters(
            in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        )
        guard let schemeRange = input.range(of: "://"),
              schemeRange.lowerBound > input.startIndex else { return nil }
        let scheme = input[..<schemeRange.lowerBound].lowercased()
        guard scheme == "http" || scheme == "https" else { return nil }

        var rest = String(input[schemeRange.upperBound...])
        if let hash = rest.firstIndex(of: "#") { rest = String(rest[..<hash]) }

        var query = ""
        var beforeQuery = rest
        if let qm = rest.firstIndex(of: "?") {
            beforeQuery = String(rest[..<qm])
            query = String(rest[rest.index(after: qm)...])
        }

        let authority: String
        var path: String
        if let slash = beforeQuery.firstIndex(of: "/") {
            authority = String(beforeQuery[..<slash])
            path = String(beforeQuery[slash...])
        } else {
            authority = beforeQuery
            path = "/"
        }

        if authority.contains(where: { $0 == "@" || $0 == "[" || $0 == "]" }) { return nil }
        var host = authority
        var port: Int?
        if let colon = authority.lastIndex(of: ":") {
            host = String(authority[..<colon])
            let portText = authority[authority.index(after: colon)...]
            if !portText.isEmpty {
                guard portText.count <= 5,
                      portText.unicodeScalars.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }),
                      let value = Int(portText), value >= 1, value <= 65535 else { return nil }
                port = value
            }
        }
        guard !host.isEmpty, !host.unicodeScalars.contains(where: isInvalidHostScalar) else { return nil }
        host = host.lowercased()
        if port == (scheme == "https" ? 443 : 80) { port = nil }

        if path.count > 1 && path.hasSuffix("/") { path.removeLast() }

        var segments: [(key: [UInt8], segment: String)] = []
        for segment in query.split(separator: "&", omittingEmptySubsequences: true) {
            let key = segment.firstIndex(of: "=").map { String(segment[..<$0]) } ?? String(segment)
            let lowerKey = key.lowercased()
            if lowerKey.hasPrefix("utm_") || trackingParams.contains(lowerKey) { continue }
            segments.append((Array(encode(key).utf8), encode(String(segment))))
        }
        segments.sort { a, b in
            if a.key != b.key { return a.key.lexicographicallyPrecedes(b.key) }
            return Array(a.segment.utf8).lexicographicallyPrecedes(Array(b.segment.utf8))
        }

        var out = "\(scheme)://\(host)"
        if let port { out += ":\(port)" }
        out += encode(path)
        if !segments.isEmpty {
            out += "?" + segments.map(\.segment).joined(separator: "&")
        }
        return out
    }

    /// Mirrors Dart's `[\s\x00-\x1f\x7f\\]` host check.
    private static func isInvalidHostScalar(_ s: Unicode.Scalar) -> Bool {
        s.value <= 0x1F || s.value == 0x7F || s == "\\" || s.properties.isWhitespace || s.value == 0xFEFF
    }

    private static func encode(_ s: String) -> String {
        var out = ""
        for scalar in s.unicodeScalars {
            if scalar.value <= 0x20 || scalar.value >= 0x7F {
                for byte in String(scalar).utf8 {
                    out += String(format: "%%%02X", byte)
                }
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}
