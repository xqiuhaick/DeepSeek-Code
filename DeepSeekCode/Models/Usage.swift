import Foundation
import Observation

// MARK: - Usage tracking
// Captures token usage reported by the API (stream_options.include_usage) and
// derives the stats + heatmap shown in the Usage view.

/// DeepSeek V4 pricing (CNY per 1M tokens).
struct ModelPricing {
    let cacheHitPerM: Double
    let cacheMissPerM: Double
    let outputPerM: Double

    static func forModel(_ model: DeepSeekModel) -> Self {
        switch model {
        case .flash:
            return Self(cacheHitPerM: 0.02, cacheMissPerM: 1.0, outputPerM: 2.0)
        case .pro:
            return Self(cacheHitPerM: 0.025, cacheMissPerM: 3.0, outputPerM: 6.0)
        }
    }

    func cost(cacheHit: Int, cacheMiss: Int, output: Int) -> Double {
        Double(cacheMiss) / 1_000_000 * cacheMissPerM
        + Double(cacheHit) / 1_000_000 * cacheHitPerM
        + Double(output) / 1_000_000 * outputPerM
    }

    func savings(cacheHit: Int) -> Double {
        Double(cacheHit) / 1_000_000 * (cacheMissPerM - cacheHitPerM)
    }
}

struct UsageDay: Codable {
    var date: String              // "yyyy-MM-dd"
    var promptTokens: Int = 0
    var completionTokens: Int = 0
    var cacheHitTokens: Int = 0
    var cacheMissTokens: Int = 0
    var cost: Double = 0
    var savings: Double = 0

    var totalTokens: Int { promptTokens + completionTokens }
}

@Observable
@MainActor
final class UsageStore {
    /// Keyed by "yyyy-MM-dd".
    var days: [String: UsageDay] = [:]
    var totalSessions: Int = 0
    var totalMessages: Int = 0

    @ObservationIgnored private static let key = "ds_usage_v1"
    @ObservationIgnored private var saveTask: Task<Void, Never>?

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init() { load() }

    static func key(for date: Date) -> String { formatter.string(from: date) }

    // MARK: Recording

    func record(prompt: Int, completion: Int, cacheHit: Int, cacheMiss: Int, model: DeepSeekModel) {
        let k = Self.key(for: Date())
        var day = days[k] ?? UsageDay(date: k)
        day.promptTokens += prompt
        day.completionTokens += completion
        day.cacheHitTokens += cacheHit
        day.cacheMissTokens += cacheMiss

        let pricing = ModelPricing.forModel(model)
        day.cost += pricing.cost(cacheHit: cacheHit, cacheMiss: cacheMiss, output: completion)
        day.savings += pricing.savings(cacheHit: cacheHit)
        days[k] = day
        scheduleSave()
    }

    func incrementSession() { totalSessions += 1; scheduleSave() }
    func incrementMessage() { totalMessages += 1; scheduleSave() }

    func flushSave() {
        saveTask?.cancel()
        saveTask = nil
        saveNow()
    }

    // MARK: Derived stats

    var totalTokens: Int { days.values.reduce(0) { $0 + $1.totalTokens } }
    var totalCost: Double { days.values.reduce(0) { $0 + $1.cost } }
    var totalSavings: Double { days.values.reduce(0) { $0 + $1.savings } }

    var activeDays: Int { days.values.filter { $0.totalTokens > 0 }.count }

    var cacheHitRate: Double {
        let hit = days.values.reduce(0) { $0 + $1.cacheHitTokens }
        let miss = days.values.reduce(0) { $0 + $1.cacheMissTokens }
        let total = hit + miss
        return total == 0 ? 0 : Double(hit) / Double(total)
    }

    /// Consecutive active days ending today (or yesterday).
    var currentStreak: Int {
        var streak = 0
        var cursor = Date()
        let cal = Calendar.current
        // Allow the streak to count even if today has no usage yet.
        if (days[Self.key(for: cursor)]?.totalTokens ?? 0) == 0 {
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        while (days[Self.key(for: cursor)]?.totalTokens ?? 0) > 0 {
            streak += 1
            cursor = cal.date(byAdding: .day, value: -1, to: cursor) ?? cursor
        }
        return streak
    }

    var longestStreak: Int {
        let activeKeys = Set(days.values.filter { $0.totalTokens > 0 }.map { $0.date })
        guard !activeKeys.isEmpty else { return 0 }
        let cal = Calendar.current
        var best = 0
        for key in activeKeys {
            guard let date = Self.formatter.date(from: key) else { continue }
            // Count only if this is a run start (previous day not active).
            let prev = Self.key(for: cal.date(byAdding: .day, value: -1, to: date) ?? date)
            if activeKeys.contains(prev) { continue }
            var len = 0
            var cursor = date
            while activeKeys.contains(Self.key(for: cursor)) {
                len += 1
                cursor = cal.date(byAdding: .day, value: 1, to: cursor) ?? cursor
            }
            best = max(best, len)
        }
        return best
    }

    func tokens(on date: Date) -> Int { days[Self.key(for: date)]?.totalTokens ?? 0 }

    /// Last N calendar days for heatmap (oldest first).
    func daysForHeatmap(days count: Int) -> [UsageDay] {
        let cal = Calendar.current
        var out: [UsageDay] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            guard let date = cal.date(byAdding: .day, value: -offset, to: Date()) else { continue }
            let k = Self.key(for: date)
            out.append(days[k] ?? UsageDay(date: k))
        }
        return out
    }

    /// Earliest day with any usage — used to size the "全部" heatmap window.
    var earliestActiveDate: Date? {
        days.values
            .filter { $0.totalTokens > 0 }
            .compactMap { Self.formatter.date(from: $0.date) }
            .min()
    }

    // MARK: Persistence

    private struct Snapshot: Codable {
        var days: [String: UsageDay]
        var totalSessions: Int
        var totalMessages: Int
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            saveNow()
        }
    }

    private func saveNow() {
        let snap = Snapshot(days: days, totalSessions: totalSessions, totalMessages: totalMessages)
        if let data = try? JSONEncoder().encode(snap) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let snap = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        days = snap.days
        totalSessions = snap.totalSessions
        totalMessages = snap.totalMessages
    }
}
