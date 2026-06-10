import SwiftUI

enum SyntaxHighlighter {
    /// Lightweight keyword coloring for code preview.
    static func highlight(_ text: String, path: String) -> AttributedString {
        var result = AttributedString(text)
        let ext = (path as NSString).pathExtension.lowercased()
        let keywords: [String]
        switch ext {
        case "swift":
            keywords = ["import", "struct", "class", "func", "var", "let", "return", "private", "public", "enum", "async", "await"]
        case "ts", "tsx", "js", "jsx":
            keywords = ["import", "export", "function", "const", "let", "return", "async", "await", "class", "interface"]
        case "py":
            keywords = ["import", "def", "class", "return", "async", "await", "with", "from"]
        default:
            return result
        }
        for kw in keywords {
            var search = text.startIndex
            while search < text.endIndex,
                  let range = text.range(of: kw, range: search..<text.endIndex) {
                let before = range.lowerBound > text.startIndex ? text[text.index(before: range.lowerBound)] : " "
                let after = range.upperBound < text.endIndex ? text[range.upperBound] : " "
                if !before.isLetter && before != "_" && !after.isLetter && after != "_" {
                    if let attrRange = Range<AttributedString.Index>(range, in: result) {
                        result[attrRange].foregroundColor = Color(red: 0.35, green: 0.45, blue: 0.95)
                    }
                }
                search = range.upperBound
            }
        }
        return result
    }
}
