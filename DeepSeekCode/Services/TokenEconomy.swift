import Foundation

// MARK: - Token economy
// Compresses tool results and history snippets before they enter the LLM context,
// preserving paths, errors, and decision-critical lines (Kun-style token ROI).

enum TokenEconomy {

    static let defaultMaxToolResultChars = 12_000
    static let defaultMaxLineLength = 500

    /// Compress a tool result string for the LLM while keeping actionable detail.
    static func compressToolResult(_ text: String, maxChars: Int = defaultMaxToolResultChars) -> String {
        guard text.count > maxChars else { return text }
        let lines = text.components(separatedBy: .newlines)
        var kept: [String] = []
        var total = 0
        let headBudget = maxChars / 3
        let tailBudget = maxChars / 3

        // Head: first lines up to headBudget
        for line in lines {
            let clipped = clipLine(line)
            if total + clipped.count > headBudget { break }
            kept.append(clipped)
            total += clipped.count + 1
        }

        // Tail: last lines up to tailBudget
        var tailLines: [String] = []
        var tailTotal = 0
        for line in lines.reversed() {
            let clipped = clipLine(line)
            if tailTotal + clipped.count > tailBudget { break }
            tailLines.insert(clipped, at: 0)
            tailTotal += clipped.count + 1
        }

        // Middle: error/warning/path lines
        var middle: [String] = []
        let middleBudget = maxChars - total - tailTotal - 200
        var middleTotal = 0
        let skipHead = kept.count
        let skipTail = max(0, lines.count - tailLines.count)
        if skipHead < skipTail {
            for line in lines[skipHead..<skipTail] {
                guard isImportantLine(line) else { continue }
                let clipped = clipLine(line)
                if middleTotal + clipped.count > middleBudget { break }
                middle.append(clipped)
                middleTotal += clipped.count + 1
            }
        }

        let omitted = max(0, lines.count - kept.count - tailLines.count - middle.count)
        var out = kept.joined(separator: "\n")
        if !middle.isEmpty {
            out += "\n\n[... \(omitted) lines omitted; preserved important lines ...]\n"
            out += middle.joined(separator: "\n")
        } else if omitted > 0 {
            out += "\n\n[... \(omitted) lines omitted ...]\n"
        }
        if !tailLines.isEmpty {
            out += "\n" + tailLines.joined(separator: "\n")
        }
        if out.count > maxChars {
            out = String(out.prefix(maxChars)) + "\n[truncated]"
        }
        return out
    }

    private static func clipLine(_ line: String) -> String {
        guard line.count > defaultMaxLineLength else { return line }
        return String(line.prefix(defaultMaxLineLength)) + "…"
    }

    private static func isImportantLine(_ line: String) -> Bool {
        let lower = line.lowercased()
        if line.contains("error") || line.contains("Error") || line.contains("失败") { return true }
        if line.contains("warning") || line.contains("Warning") || line.contains("警告") { return true }
        if line.contains("fatal") || line.contains("exception") { return true }
        if line.contains("/") && (line.contains(".swift") || line.contains(".ts") || line.contains(".py")) { return true }
        if lower.contains("failed") || lower.contains("cannot") || lower.contains("denied") { return true }
        return false
    }
}
