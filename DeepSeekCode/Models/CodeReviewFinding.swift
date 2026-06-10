import Foundation

enum ReviewSeverity: String, Codable, CaseIterable, Identifiable {
    case critical, major, minor, suggestion
    var id: String { rawValue }
    var label: String {
        switch self {
        case .critical: return "严重"
        case .major: return "重要"
        case .minor: return "次要"
        case .suggestion: return "建议"
        }
    }
    var colorName: String {
        switch self {
        case .critical: return "failure"
        case .major: return "warning"
        case .minor: return "secondary"
        case .suggestion: return "accent"
        }
    }
}

struct CodeReviewFinding: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var severity: ReviewSeverity
    var title: String
    var detail: String
    var file: String?
    var line: Int?
}

enum CodeReviewParser {
    /// Parse JSON array or markdown bullets from agent review output.
    static func parse(_ text: String) -> [CodeReviewFinding] {
        if let data = extractJSONArray(from: text),
           let items = try? JSONDecoder().decode([CodeReviewFinding].self, from: data) {
            return items
        }
        var findings: [CodeReviewFinding] = []
        for line in text.components(separatedBy: .newlines) {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("-") || t.hasPrefix("*") else { continue }
            let body = String(t.dropFirst()).trimmingCharacters(in: .whitespaces)
            let severity: ReviewSeverity
            if body.lowercased().contains("critical") || body.contains("严重") { severity = .critical }
            else if body.lowercased().contains("major") || body.contains("重要") { severity = .major }
            else if body.lowercased().contains("suggestion") || body.contains("建议") { severity = .suggestion }
            else { severity = .minor }
            findings.append(CodeReviewFinding(severity: severity, title: String(body.prefix(120)), detail: body))
        }
        return findings
    }

    private static func extractJSONArray(from text: String) -> Data? {
        guard let start = text.range(of: "["), let end = text.range(of: "]", options: .backwards) else { return nil }
        return String(text[start.lowerBound...end.upperBound]).data(using: .utf8)
    }
}
