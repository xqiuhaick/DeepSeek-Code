import Foundation
import Observation

// MARK: - Todo

/// Status of an agent-managed todo. Mirrors Kun's pending / in_progress / completed.
enum TodoStatus: String, CaseIterable, Codable, Identifiable {
    case pending     = "pending"
    case inProgress  = "in_progress"
    case completed   = "completed"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .pending:    return "Pending"
        case .inProgress: return "In Progress"
        case .completed:  return "Completed"
        }
    }

    var sfSymbol: String {
        switch self {
        case .pending:    return "circle"
        case .inProgress: return "circle.lefthalf.filled"
        case .completed:  return "checkmark.circle.fill"
        }
    }
}

/// A single todo, owned by a thread. Updated either by the user or the agent's
/// `update_plan` tool — making the plan a live, shared artifact.
@Observable
@MainActor
final class TodoItem: Identifiable, Hashable {
    nonisolated let id: UUID
    var title: String
    var status: TodoStatus
    let threadId: UUID
    var createdAt: Date

    init(id: UUID = UUID(), title: String, status: TodoStatus = .pending, threadId: UUID) {
        self.id = id
        self.title = title
        self.status = status
        self.threadId = threadId
        self.createdAt = Date()
    }

    nonisolated static func == (lhs: TodoItem, rhs: TodoItem) -> Bool { lhs.id == rhs.id }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(id) }

    func cycle() {
        switch status {
        case .pending:    status = .inProgress
        case .inProgress: status = .completed
        case .completed:  status = .pending
        }
    }
}
