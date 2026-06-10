import Foundation

// MARK: - Per-thread message queue
// Queue user messages while the agent is busy; flushed when the turn completes.

struct QueuedMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let attachmentPaths: [String]
}

@MainActor
final class MessageQueue {
    private var queues: [UUID: [QueuedMessage]] = [:]

    func enqueue(threadID: UUID, text: String, attachments: [ComposerAttachment] = []) {
        var paths: [String] = []
        for a in attachments {
            if case .file(let path) = a { paths.append(path) }
        }
        queues[threadID, default: []].append(QueuedMessage(text: text, attachmentPaths: paths))
    }

    func pendingCount(for threadID: UUID) -> Int {
        queues[threadID]?.count ?? 0
    }

    func dequeueAll(for threadID: UUID) -> [QueuedMessage] {
        let items = queues[threadID] ?? []
        queues[threadID] = nil
        return items
    }

    func clear(for threadID: UUID) {
        queues[threadID] = nil
    }
}
