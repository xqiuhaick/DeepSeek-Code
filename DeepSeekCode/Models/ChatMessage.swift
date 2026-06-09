import Foundation
import Observation

// MARK: - Message Role

enum MessageRole: String, Codable {
    case user
    case assistant
    case system
    case tool
}

// MARK: - Attached image

struct MessageImage: Identifiable, Codable, Sendable {
    var id = UUID()
    var base64: String
    var mime: String
    var name: String

    var dataURL: String { "data:\(mime);base64,\(base64)" }
}

// MARK: - ChatMessage

@Observable
@MainActor
final class ChatMessage: Identifiable {
    nonisolated let id: UUID
    var role: MessageRole
    var content: String
    var timestamp: Date
    var isStreaming: Bool

    /// R1 reasoning trace, shown collapsed above the answer.
    var reasoning: String?

    /// Tool calls this assistant message is requesting (drives the next agent step).
    var toolCalls: [ToolCall]

    /// For `.tool` messages: the id of the call this is responding to.
    var toolCallId: String?

    /// For `.tool` messages: live UI state for the tool card.
    var invocation: ToolInvocation?

    /// Images attached by the user (sent to vision-capable models).
    var images: [MessageImage]

    init(
        id: UUID = UUID(),
        role: MessageRole,
        content: String,
        isStreaming: Bool = false,
        toolCalls: [ToolCall] = [],
        toolCallId: String? = nil,
        images: [MessageImage] = []
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = Date()
        self.isStreaming = isStreaming
        self.toolCalls = toolCalls
        self.toolCallId = toolCallId
        self.images = images
    }
}
