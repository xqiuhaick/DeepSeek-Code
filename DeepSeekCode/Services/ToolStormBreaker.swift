import Foundation

// MARK: - Tool storm breaker
// Suppresses repeated identical tool calls within a single turn (Kun-style).

struct ToolStormBreaker {
    private var recent: [(name: String, args: String, count: Int)] = []
    private let maxRepeats: Int

    init(maxRepeats: Int = 3) {
        self.maxRepeats = maxRepeats
    }

    mutating func reset() { recent.removeAll() }

    /// Returns true if the call should be suppressed.
    mutating func shouldSuppress(_ call: ToolCall) -> Bool {
        let key = call.name + ":" + normalizedArgs(call.arguments)
        if let idx = recent.firstIndex(where: { $0.name == call.name && $0.args == normalizedArgs(call.arguments) }) {
            recent[idx].count += 1
            return recent[idx].count > maxRepeats
        }
        recent.append((name: call.name, args: normalizedArgs(call.arguments), count: 1))
        return false
    }

    private func normalizedArgs(_ args: String) -> String {
        args.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
