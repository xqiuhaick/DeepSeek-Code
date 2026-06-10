import Foundation

enum ClawTaskDetector {
    struct DetectedClawTask {
        var name: String
        var prompt: String
        var channelLabel: String
    }

    /// Detect requests like "在微信里每天提醒我…"
    static func detect(in text: String, channelLabel: String = "微信") -> DetectedClawTask? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let keywords = ["微信", "飞书", "lark", "im", "群里", "频道", "claw"]
        guard keywords.contains(where: { t.localizedCaseInsensitiveContains($0) }) else { return nil }
        let scheduleWords = ["每天", "定时", "提醒", "自动", "schedule", "cron"]
        guard scheduleWords.contains(where: { t.contains($0) }) else { return nil }
        return DetectedClawTask(name: String(t.prefix(36)), prompt: t, channelLabel: channelLabel)
    }
}
