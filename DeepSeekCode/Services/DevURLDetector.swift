import Foundation

enum DevURLDetector {
    private static let pattern = #"https?://(?:localhost|127\.0\.0\.1):\d+(?:/[^\s\)\]\"']*)?"#

    static func firstURL(in text: String) -> URL? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let raw = ns.substring(with: match.range)
        return URL(string: raw)
    }

    static func allURLs(in text: String) -> [URL] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap {
            URL(string: ns.substring(with: $0.range))
        }
    }
}
