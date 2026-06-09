import Foundation

// MARK: - Task run log
// One execution of a scheduled (or manually triggered) automation task. Captures
// the full lifecycle so the user can see whether a task actually ran and how it went.

enum TaskRunStatus: String, Codable, Hashable {
    case running
    case success
    case failed

    var label: String {
        switch self {
        case .running: return "运行中"
        case .success: return "成功"
        case .failed:  return "失败"
        }
    }
}

enum TaskRunTrigger: String, Codable, Hashable {
    case schedule
    case manual
    case retry

    var label: String {
        switch self {
        case .schedule: return "定时"
        case .manual:   return "手动"
        case .retry:    return "重试"
        }
    }
}

struct TaskRun: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var taskID: UUID
    var taskName: String
    var threadID: UUID?
    var startedAt: Date = Date()
    var endedAt: Date?
    var status: TaskRunStatus = .running
    var trigger: TaskRunTrigger = .schedule
    var error: String?

    // Telemetry, filled in at finalize time.
    var promptTokens: Int = 0
    var completionTokens: Int = 0
    var cost: Double = 0
    var changedFiles: [String] = []

    // Retry bookkeeping.
    var attempt: Int = 1

    var durationSeconds: Int? {
        guard let endedAt else { return nil }
        return max(0, Int(endedAt.timeIntervalSince(startedAt).rounded()))
    }

    var totalTokens: Int { promptTokens + completionTokens }
}
