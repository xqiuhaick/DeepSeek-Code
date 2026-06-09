import Foundation

@MainActor
enum TimelineProjector {
    static func project(messages: [ChatMessage], events: [RuntimeEvent]) -> [Turn] {
        if !events.isEmpty {
            return projectFromEvents(messages: messages, events: events)
        }
        return projectFromMessages(messages)
    }

    private static func projectFromEvents(messages: [ChatMessage], events: [RuntimeEvent]) -> [Turn] {
        let messageMap = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
        let grouped = Dictionary(grouping: events.sorted { $0.timestamp < $1.timestamp }, by: { $0.turnID })
        let orderedTurnIDs = events
            .sorted { $0.timestamp < $1.timestamp }
            .map(\.turnID)
            .reduce(into: [UUID]()) { acc, id in
                if !acc.contains(id) { acc.append(id) }
            }

        return orderedTurnIDs.enumerated().compactMap { index, turnID in
            guard let turnEvents = grouped[turnID] else { return nil }
            let messageIDs = turnEvents.compactMap(\.messageID).reduce(into: [UUID]()) { acc, id in
                if !acc.contains(id) { acc.append(id) }
            }
            let blocks = buildBlocks(messages: messageMap, events: turnEvents)
            let startedAt = turnEvents.first?.timestamp ?? Date()
            let endedAt = turnEvents.last?.timestamp
            let state = turnState(from: turnEvents)
            let summary = blocks.last?.summary ?? blocks.last?.text
            return Turn(
                id: turnID,
                index: index,
                startedAt: startedAt,
                endedAt: endedAt,
                state: state,
                messageIDs: messageIDs,
                blocks: blocks,
                eventIDs: turnEvents.map(\.id),
                summary: summary
            )
        }
    }

    private static func projectFromMessages(_ messages: [ChatMessage]) -> [Turn] {
        var turns: [Turn] = []
        var current: Turn?

        func flush() {
            if let turn = current {
                turns.append(turn)
            }
            current = nil
        }

        for message in messages {
            if message.role == .user || current == nil {
                flush()
                let blocks = buildBlocks(message: message)
                current = Turn(
                    id: UUID(stableSeed: "turn-\(message.id)"),
                    index: turns.count,
                    startedAt: message.timestamp,
                    endedAt: message.timestamp,
                    state: .completed,
                    messageIDs: [message.id],
                    blocks: blocks,
                    eventIDs: [],
                    summary: blocks.last?.summary ?? blocks.last?.text
                )
                continue
            }

            guard var turn = current else { continue }
            turn.messageIDs.append(message.id)
            turn.endedAt = message.timestamp
            turn.blocks.append(contentsOf: buildBlocks(message: message))
            turn.summary = turn.blocks.last?.summary ?? turn.blocks.last?.text
            current = turn
        }

        flush()
        return turns.enumerated().map { index, turn in
            var mutable = turn
            mutable.index = index
            return mutable
        }
    }

    private static func buildBlocks(messages: [UUID: ChatMessage], events: [RuntimeEvent]) -> [TurnBlock] {
        var blocks: [TurnBlock] = []
        var renderedMessageIDs = Set<UUID>()
        var toolBlockIndexByMessageID: [UUID: Int] = [:]

        for event in events {
            if let messageID = event.messageID, let message = messages[messageID] {
                if renderedMessageIDs.contains(messageID) {
                    // The approval request rides on the same tool message as toolCallStarted;
                    // merge its risk/preview metadata into the existing tool block instead of
                    // rendering a second card.
                    if event.kind == .approvalRequested, let idx = toolBlockIndexByMessageID[messageID] {
                        mergeApproval(into: &blocks[idx], from: event)
                    }
                    continue
                }
                renderedMessageIDs.insert(messageID)
                let built = buildBlocks(message: message, event: event)
                if message.role == .tool, let offset = built.firstIndex(where: { $0.kind == .tool }) {
                    toolBlockIndexByMessageID[messageID] = blocks.count + offset
                }
                blocks.append(contentsOf: built)
                if event.kind == .approvalRequested, let idx = toolBlockIndexByMessageID[messageID] {
                    mergeApproval(into: &blocks[idx], from: event)
                }
                continue
            }
            switch event.kind {
            case .approvalRequested:
                blocks.append(TurnBlock(
                    id: UUID(stableSeed: "approval-\(event.id)"),
                    kind: .approval,
                    messageID: event.messageID,
                    eventID: event.id,
                    title: event.title ?? "Approval",
                    text: event.text ?? "",
                    isStreaming: false,
                    summary: event.summary,
                    detail: event.detail,
                    diffText: event.diffText,
                    toolCall: event.toolCall,
                    timestamp: event.timestamp,
                    metadata: event.metadata
                ))
            default:
                // Lifecycle / streaming-delta events (turnStarted, turnCompleted,
                // assistantTextDelta, toolOutputDelta, …) are internal bookkeeping.
                // They must not render as their own cards — doing so produced the
                // stray "turnStarted" box and echoed content. Skip them.
                break
            }
        }
        return blocks
    }

    /// Fold an approval-request event's metadata (risk, cwd, command) and pre-execution
    /// preview diff into the tool block it belongs to.
    private static func mergeApproval(into block: inout TurnBlock, from event: RuntimeEvent) {
        if let meta = event.metadata {
            var merged = block.metadata ?? [:]
            for (k, v) in meta { merged[k] = v }
            block.metadata = merged
        }
        if (block.diffText?.isEmpty ?? true), let preview = event.diffText, !preview.isEmpty {
            block.diffText = preview
        }
    }

    private static func buildBlocks(message: ChatMessage, event: RuntimeEvent? = nil) -> [TurnBlock] {
        var blocks: [TurnBlock] = []
        let eventID = event?.id
        let timestamp = event?.timestamp ?? message.timestamp

        switch message.role {
        case .user:
            blocks.append(TurnBlock(
                id: UUID(stableSeed: "\(message.id)-user"),
                kind: .user,
                messageID: message.id,
                eventID: eventID,
                title: "User",
                text: message.content,
                isStreaming: false,
                summary: message.content.isEmpty ? nil : String(message.content.prefix(120)),
                detail: nil,
                diffText: nil,
                toolCall: nil,
                timestamp: timestamp
            ))
        case .assistant:
            if let reasoning = message.reasoning, !reasoning.isEmpty {
                blocks.append(TurnBlock(
                    id: UUID(stableSeed: "\(message.id)-reasoning"),
                    kind: .reasoning,
                    messageID: message.id,
                    eventID: eventID,
                    title: "Reasoning",
                    text: reasoning,
                    isStreaming: message.isStreaming && message.content.isEmpty,
                    summary: String(reasoning.prefix(120)),
                    detail: reasoning,
                    diffText: nil,
                    toolCall: nil,
                    timestamp: timestamp
                ))
            }
            if !message.content.isEmpty || message.isStreaming {
                blocks.append(TurnBlock(
                    id: UUID(stableSeed: "\(message.id)-assistant"),
                    kind: .assistant,
                    messageID: message.id,
                    eventID: eventID,
                    title: "Assistant",
                    text: message.content,
                    isStreaming: message.isStreaming,
                    summary: message.content.isEmpty ? (message.isStreaming ? "Streaming" : nil) : String(message.content.prefix(120)),
                    detail: nil,
                    diffText: nil,
                    toolCall: nil,
                    timestamp: timestamp
                ))
            }
        case .tool:
            let inv = message.invocation
            var meta: [String: String] = [:]
            if let exit = inv?.result?.exitCode { meta["exit"] = "\(exit)" }
            if let ms = inv?.result?.durationMs { meta["ms"] = "\(ms)" }
            if let add = inv?.result?.additions { meta["add"] = "\(add)" }
            if let del = inv?.result?.deletions { meta["del"] = "\(del)" }
            blocks.append(TurnBlock(
                id: UUID(stableSeed: "\(message.id)-tool"),
                kind: .tool,
                messageID: message.id,
                eventID: eventID,
                title: inv?.title ?? "Tool",
                text: message.content,
                isStreaming: inv?.status == .running,
                summary: inv?.result?.summary ?? inv?.title,
                detail: inv?.result?.detail,
                diffText: inv?.result?.diffText,
                toolCall: inv?.call,
                timestamp: timestamp,
                toolStatus: inv?.status,
                metadata: meta.isEmpty ? nil : meta,
                resolvedPath: inv?.result?.resolvedPath,
                grepMatches: inv?.result?.grepMatches
            ))
        case .system:
            break
        }

        return blocks
    }

    private static func turnState(from events: [RuntimeEvent]) -> TurnState {
        if events.contains(where: { $0.kind == .turnInterrupted }) {
            return .interrupted
        }
        if events.contains(where: { $0.kind == .turnCompleted }) {
            return .completed
        }
        return .active
    }
}
