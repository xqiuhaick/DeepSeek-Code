import Foundation
import Observation

// MARK: - Recurrence

/// How often a scheduled task fires. Kept deliberately simple (no full cron parser)
/// while still covering the common cases DeepSeek GUI exposes.
enum Recurrence: Codable, Hashable {
    case everyMinutes(Int)
    case hourly
    case daily(hour: Int, minute: Int)
    case weekly(weekday: Int, hour: Int, minute: Int)   // weekday: 1 = Sunday … 7 = Saturday
    case at(Date)   // one-shot at a specific time

    var label: String {
        switch self {
        case .everyMinutes(let m):  return "每 \(m) 分钟"
        case .hourly:               return "每小时"
        case .daily(let h, let m):  return String(format: "每天 %02d:%02d", h, m)
        case .weekly(let wd, let h, let m):
            return "每\(Recurrence.weekdayName(wd)) " + String(format: "%02d:%02d", h, m)
        case .at(let date):
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd HH:mm"
            return "一次性 · \(f.string(from: date))"
        }
    }

    static func weekdayName(_ wd: Int) -> String {
        let names = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        return (1...7).contains(wd) ? names[wd] : "?"
    }

    /// Next fire date strictly after `reference`.
    func nextDate(after reference: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .everyMinutes(let m):
            return reference.addingTimeInterval(Double(max(1, m)) * 60)
        case .hourly:
            return reference.addingTimeInterval(3600)
        case .daily(let h, let m):
            var comps = DateComponents(); comps.hour = h; comps.minute = m
            return calendar.nextDate(after: reference, matching: comps,
                                     matchingPolicy: .nextTime) ?? reference.addingTimeInterval(86_400)
        case .weekly(let wd, let h, let m):
            var comps = DateComponents(); comps.weekday = wd; comps.hour = h; comps.minute = m
            return calendar.nextDate(after: reference, matching: comps,
                                     matchingPolicy: .nextTime) ?? reference.addingTimeInterval(604_800)
        case .at(let date):
            return date > reference ? date : reference.addingTimeInterval(86_400 * 365)
        }
    }

    var isOneShot: Bool {
        if case .at = self { return true }
        return false
    }
}

// MARK: - Scheduled task

/// A prompt that the agent runs automatically on a recurrence. Persisted to disk.
struct ScheduledTask: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var prompt: String
    var recurrence: Recurrence
    var workspacePath: String?
    var enabled: Bool = true
    var lastRun: Date?
    var nextRun: Date?
    var createdAt: Date = Date()

    // MARK: Failure-retry policy
    /// How many times to automatically re-run after a failed run (0 = no retry).
    var maxRetries: Int = 0
    /// Minutes to wait before each retry.
    var retryDelayMinutes: Int = 5

    /// Recompute `nextRun` from now (or `lastRun` if later).
    mutating func reschedule(from date: Date = Date()) {
        let base = max(date, lastRun ?? date)
        nextRun = recurrence.nextDate(after: base)
    }
}

// Tolerant decoding so tasks.json written before the retry-policy fields existed still
// loads (synthesized Codable does NOT apply property defaults for missing keys). Placed
// in an extension so the memberwise initializer is preserved.
extension ScheduledTask {
    enum CodingKeys: String, CodingKey {
        case id, name, prompt, recurrence, workspacePath, enabled
        case lastRun, nextRun, createdAt, maxRetries, retryDelayMinutes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        prompt = try c.decode(String.self, forKey: .prompt)
        recurrence = try c.decode(Recurrence.self, forKey: .recurrence)
        workspacePath = try c.decodeIfPresent(String.self, forKey: .workspacePath)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        lastRun = try c.decodeIfPresent(Date.self, forKey: .lastRun)
        nextRun = try c.decodeIfPresent(Date.self, forKey: .nextRun)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        maxRetries = try c.decodeIfPresent(Int.self, forKey: .maxRetries) ?? 0
        retryDelayMinutes = try c.decodeIfPresent(Int.self, forKey: .retryDelayMinutes) ?? 5
    }
}
