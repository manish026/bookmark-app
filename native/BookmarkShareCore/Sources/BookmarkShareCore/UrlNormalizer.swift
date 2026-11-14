import Foundation

/// Swift mirror of `packages/core/lib/src/url_normalizer.dart`.
///
/// The share extensions must produce byte-identical output to the Dart code,
/// otherwise the SHA-256 document id differs and dedupe breaks.
/// `packages/core/test/fixtures/url_normalization.json` is the shared source
/// of truth (inputs, expected output and expected id) and is executed by
/// `UrlNormalizerTests`.
///
/// Everything works on Unicode scalars, never on `Character`s: a grapheme
/// cluster such as `#` + U+0301 must still be found as a `#`, and Swift's
/// `String ==`, `hasPrefix` and `lowercased()` are Unicode-aware where Dart's
/// code-unit operations are not.
///
/// Rules: trim (Unicode White_Space plus U+FEFF, as Dart `String.trim`); the
/// trimmed input must be at most `maxLength` UTF-16 code units; scheme must be
/// http or https (ASCII case-insensitive) followed by `://`; userinfo, IPv6
/// literals and authorities with more than one `:` are rejected; host lowercased ASCII-only (`A`-`Z` only, and never
/// inside an existing `%XX` escape); empty path becomes `/`; default ports (80
/// for http, 443 for https) removed; fragment removed; `utm_*` and
/// `trackingParams` removed (key compared ASCII case-insensitively); remaining
/// query segments sorted by key, ties by whole segment, empty segments
/// dropped; all trailing slashes on the path are removed unless the path
/// is just `/`; characters below 0x21 and above 0x7E in host, path and query
/// are percent-encoded as UTF-8 with uppercase hex; existing `%XX` escapes are
/// kept verbatim. The result is ASCII-only and is rejected when longer than
/// `maxLength`.
public enum UrlNormalizer {
    /// Query parameters removed because they only track the share.
    public static let trackingParams: Set<String> = [
        "fbclid", "gclid", "igshid", "igsh", "mc_cid", "mc_eid",
        "ref", "ref_src", "s", "si", "feature", "spm",
    ]

    /// Firestore rules cap `url` and `normalizedUrl` at 2048. Counted in UTF-16
    /// code units, never fewer than the code points the rules may count, so
    /// this is never looser than the rules.
    public static let maxLength = 2048

    private typealias Scalars = [Unicode.Scalar]
    private static let trackingParamScalars: Set<Scalars> = Set(trackingParams.map { Array($0.unicodeScalars) })

    /// Trims like Dart `String.trim()`.
    public static func trimmed(_ raw: String) -> String {
        let scalars = Array(raw.unicodeScalars)
        var lo = 0
        var hi = scalars.count
        while lo < hi, isTrimmable(scalars[lo]) { lo += 1 }
        while hi > lo, isTrimmable(scalars[hi - 1]) { hi -= 1 }
        return string(scalars[lo..<hi])
    }

    /// Returns the normalised URL, or nil when `raw` is not a valid http(s) URL.
    public static func normalize(_ raw: String) -> String? {
        let trimmedInput = trimmed(raw)
        guard trimmedInput.utf16.count <= maxLength else { return nil }
        let input = Array(trimmedInput.unicodeScalars)

        guard let schemeEnd = find(Array("://".unicodeScalars), in: input), schemeEnd > 0 else { return nil }
        let scheme = asciiLower(input[..<schemeEnd])
        let isHttps = scheme == Array("https".unicodeScalars)
        guard isHttps || scheme == Array("http".unicodeScalars) else { return nil }

        var rest = Array(input[(schemeEnd + 3)...])
        if let hash = rest.firstIndex(of: "#") { rest = Array(rest[..<hash]) }

        var query: Scalars = []
        var beforeQuery = rest
        if let qm = rest.firstIndex(of: "?") {
            beforeQuery = Array(rest[..<qm])
            query = Array(rest[(qm + 1)...])
        }

        let authority: Scalars
        var path: Scalars
        if let slash = beforeQuery.firstIndex(of: "/") {
            authority = Array(beforeQuery[..<slash])
            path = Array(beforeQuery[slash...])
        } else {
            authority = beforeQuery
            path = ["/"]
        }

        if authority.contains(where: { $0 == "@" || $0 == "[" || $0 == "]" }) { return nil }
        var host = authority
        var port: Int?
        if let colon = authority.lastIndex(of: ":") {
            guard authority.firstIndex(of: ":") == colon else { return nil }
            host = Array(authority[..<colon])
            let portText = authority[(colon + 1)...]
            if !portText.isEmpty {
                guard portText.count <= 5,
                      portText.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }),
                      let value = Int(string(portText)), value >= 1, value <= 65535 else { return nil }
                port = value
            }
        }
        guard !host.isEmpty, !host.contains(where: isInvalidHostScalar) else { return nil }
        let encodedHost = encode(lowerHost(host))
        if port == (isHttps ? 443 : 80) { port = nil }

        while path.count > 1 && path.last == "/" { path.removeLast() }

        var segments: [(key: [UInt8], segment: String)] = []
        for segment in query.split(separator: "&", omittingEmptySubsequences: true) {
            let key = segment.firstIndex(of: "=").map { Array(segment[..<$0]) } ?? Array(segment)
            let lowerKey = asciiLower(key[...])
            if lowerKey.starts(with: Array("utm_".unicodeScalars)) || trackingParamScalars.contains(lowerKey) { continue }
            segments.append((Array(encode(key).utf8), encode(Array(segment))))
        }
        segments.sort { a, b in
            if a.key != b.key { return a.key.lexicographicallyPrecedes(b.key) }
            return Array(a.segment.utf8).lexicographicallyPrecedes(Array(b.segment.utf8))
        }

        var out = "\(string(scheme[...]))://\(encodedHost)"
        if let port { out += ":\(port)" }
        out += encode(path)
        if !segments.isEmpty {
            out += "?" + segments.map(\.segment).joined(separator: "&")
        }
        guard out.utf16.count <= maxLength else { return nil }
        return out
    }

    /// Dart `String.trim` whitespace: Unicode White_Space plus the BOM.
    private static func isTrimmable(_ s: Unicode.Scalar) -> Bool {
        s.properties.isWhitespace || s.value == 0xFEFF
    }

    /// Mirrors Dart's `[\s\x00-\x1f\x7f\x85\\]` host check (Dart's `\s` lacks
    /// U+0085, hence the explicit `\x85` there; Swift's isWhitespace has it).
    private static func isInvalidHostScalar(_ s: Unicode.Scalar) -> Bool {
        s.value <= 0x1F || s.value == 0x7F || s == "\\" || s.properties.isWhitespace || s.value == 0xFEFF
    }

    private static func isUpper(_ s: Unicode.Scalar) -> Bool { s.value >= 0x41 && s.value <= 0x5A }

    private static func isHex(_ s: Unicode.Scalar) -> Bool {
        (0x30...0x39).contains(s.value) || (0x41...0x46).contains(s.value) || (0x61...0x66).contains(s.value)
    }

    private static func toLower(_ s: Unicode.Scalar) -> Unicode.Scalar {
        isUpper(s) ? Unicode.Scalar(s.value + 0x20)! : s
    }

    private static func asciiLower(_ s: ArraySlice<Unicode.Scalar>) -> Scalars { s.map(toLower) }

    /// ASCII-lowercases a host but copies `%XX` escapes verbatim, so an encoded
    /// non-ASCII host stays stable when normalised again.
    private static func lowerHost(_ host: Scalars) -> Scalars {
        var out: Scalars = []
        var i = 0
        while i < host.count {
            if host[i] == "%", i + 2 < host.count, isHex(host[i + 1]), isHex(host[i + 2]) {
                out += host[i...(i + 2)]
                i += 3
                continue
            }
            out.append(toLower(host[i]))
            i += 1
        }
        return out
    }

    private static func find(_ needle: Scalars, in haystack: Scalars) -> Int? {
        guard haystack.count >= needle.count else { return nil }
        for start in 0...(haystack.count - needle.count) where haystack[start..<(start + needle.count)].elementsEqual(needle) {
            return start
        }
        return nil
    }

    private static func string<S: Sequence>(_ scalars: S) -> String where S.Element == Unicode.Scalar {
        var s = ""
        s.unicodeScalars.append(contentsOf: scalars)
        return s
    }

    private static let hexDigits = Array("0123456789ABCDEF".unicodeScalars)

    private static func encode(_ scalars: Scalars) -> String {
        var out = String.UnicodeScalarView()
        for scalar in scalars {
            if scalar.value <= 0x20 || scalar.value >= 0x7F {
                for byte in String(scalar).utf8 {
                    out.append("%")
                    out.append(hexDigits[Int(byte >> 4)])
                    out.append(hexDigits[Int(byte & 0x0F)])
                }
            } else {
                out.append(scalar)
            }
        }
        return String(out)
    }
}
