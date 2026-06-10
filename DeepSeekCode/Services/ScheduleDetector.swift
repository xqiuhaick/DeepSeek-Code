import Foundation

// MARK: - Natural-language schedule detection

enum ScheduleDetector {

    struct DetectedSchedule {
        var name: String
        var prompt: String
        var recurrence: Recurrence
    }

    /// Detect schedule intent in user message (Chinese + English patterns).
    static func detect(in text: String) -> DetectedSchedule? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = t.lowercased()

        let scheduleKeywords = ["每天", "每小时", "每周", "定时", "自动化", "schedule", "every day", "every hour", "cron"]
        guard scheduleKeywords.contains(where: { lower.contains($0) || t.contains($0) }) else { return nil }

        var recurrence: Recurrence = .daily(hour: 9, minute: 0)
        if lower.contains("每小时") || lower.contains("every hour") {
            recurrence = .hourly
        } else if lower.contains("每") && (lower.contains("分钟") || lower.contains("minute")) {
            if let m = firstInt(in: t, after: ["每", "every"]) { recurrence = .everyMinutes(max(1, m)) }
        } else if lower.contains("每周") || lower.contains("every week") {
            recurrence = .weekly(weekday: 2, hour: 9, minute: 0)
        } else if let at = parseAtTime(t) {
            recurrence = .at(at)
        }

        let name = String(t.prefix(40))
        return DetectedSchedule(name: name.isEmpty ? "自动任务" : name, prompt: t, recurrence: recurrence)
    }

    private static func firstInt(in text: String, after markers: [String]) -> Int? {
        for marker in markers {
            guard let range = text.range(of: marker) else { continue }
            let tail = text[range.upperBound...]
            let digits = tail.prefix(while: { $0.isNumber })
            if let n = Int(digits) { return n }
        }
        return nil
    }

    private static func parseAtTime(_ text: String) -> Date? {
        // Simple "at HH:MM" or "在 14:30"
        let pattern = #"(?:at|在)\s*(\d{1,2}):(\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 3,
              let hRange = Range(match.range(at: 1), in: text),
              let mRange = Range(match.range(at: 2), in: text),
              let h = Int(text[hRange]), let m = Int(text[mRange]) else { return nil }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = h
        comps.minute = m
        comps.second = 0
        guard var date = Calendar.current.date(from: comps) else { return nil }
        if date <= Date() { date = Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date }
        return date
    }
}
