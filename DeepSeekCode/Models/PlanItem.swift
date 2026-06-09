import Foundation
import Observation

// MARK: - Plan Item Status

enum PlanItemStatus: String, CaseIterable, Identifiable {
    case todo      = "Todo"
    case inProgress = "In Progress"
    case done      = "Done"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .todo:       return "circle"
        case .inProgress: return "circle.dotted"
        case .done:       return "checkmark.circle.fill"
        }
    }
}

// MARK: - PlanItem

@Observable
final class PlanItem: Identifiable {
    var id: UUID
    var title: String
    var status: PlanItemStatus
    var threadId: UUID?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        status: PlanItemStatus = .todo,
        threadId: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.status = status
        self.threadId = threadId
        self.createdAt = Date()
    }

    func nextStatus() -> PlanItemStatus {
        switch status {
        case .todo:       return .inProgress
        case .inProgress: return .done
        case .done:       return .todo
        }
    }
}
