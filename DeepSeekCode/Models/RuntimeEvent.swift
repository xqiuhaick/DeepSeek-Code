import Foundation

enum RuntimeEventKind: String, Codable, CaseIterable {
    case turnStarted
    case turnResumed
    case turnCompleted
    case turnInterrupted
    case assistantTextDelta
    case assistantReasoningDelta
    case toolCallStarted
    case toolOutputDelta
    case toolCompleted
    case toolFailed
    case approvalRequested
    case approvalResolved
    case planUpdated
    case threadForked
    case threadArchived

    /// High-frequency deltas during streaming; timeline refresh is throttled for these.
    var isStreamingDelta: Bool {
        switch self {
        case .assistantTextDelta, .assistantReasoningDelta, .toolOutputDelta:
            return true
        default:
            return false
        }
    }
}

struct RuntimeEvent: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var turnID: UUID
    var kind: RuntimeEventKind
    var timestamp: Date = Date()
    var messageID: UUID?
    var toolCall: ToolCall?
    var toolCallID: String?
    var text: String?
    var title: String?
    var success: Bool?
    var summary: String?
    var detail: String?
    var diffText: String?
    var liveOutput: String?
    var metadata: [String: String]?

    init(
        id: UUID = UUID(),
        turnID: UUID,
        kind: RuntimeEventKind,
        timestamp: Date = Date(),
        messageID: UUID? = nil,
        toolCall: ToolCall? = nil,
        toolCallID: String? = nil,
        text: String? = nil,
        title: String? = nil,
        success: Bool? = nil,
        summary: String? = nil,
        detail: String? = nil,
        diffText: String? = nil,
        liveOutput: String? = nil,
        metadata: [String: String]? = nil
    ) {
        self.id = id
        self.turnID = turnID
        self.kind = kind
        self.timestamp = timestamp
        self.messageID = messageID
        self.toolCall = toolCall
        self.toolCallID = toolCallID
        self.text = text
        self.title = title
        self.success = success
        self.summary = summary
        self.detail = detail
        self.diffText = diffText
        self.liveOutput = liveOutput
        self.metadata = metadata
    }
}
