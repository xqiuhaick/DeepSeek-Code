import Foundation

// MARK: - Persistence
// Lightweight JSON snapshots in Application Support. Live UI/streaming state is
// not persisted; tool cards are restored as completed summaries.

enum Persistence {

    // MARK: Snapshot types

    private struct TodoSnapshot: Codable {
        var id: UUID
        var title: String
        var status: String
    }

    private struct MessageSnapshot: Codable {
        var id: UUID
        var role: String
        var content: String
        var reasoning: String?
        var toolCalls: [ToolCall]
        var toolCallId: String?
        var toolCall: ToolCall?
        var toolSucceeded: Bool?
        var toolSummary: String?
        var diffText: String?
        var detail: String?
        var images: [MessageImage]?
    }

    private struct RuntimeEventSnapshot: Codable {
        var id: UUID
        var turnID: UUID
        var kind: String
        var timestamp: Date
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
    }

    private struct TurnBlockSnapshot: Codable {
        var id: UUID
        var kind: String
        var messageID: UUID?
        var eventID: UUID?
        var title: String?
        var text: String
        var isStreaming: Bool
        var summary: String?
        var detail: String?
        var diffText: String?
        var toolCall: ToolCall?
        var timestamp: Date
    }

    private struct TurnSnapshot: Codable {
        var id: UUID
        var index: Int
        var startedAt: Date
        var endedAt: Date?
        var state: String
        var messageIDs: [UUID]
        var blocks: [TurnBlockSnapshot]
        var eventIDs: [UUID]
        var summary: String?
    }

    private struct ThreadSnapshot: Codable {
        var id: UUID
        var title: String
        var mode: String
        var workspacePath: String?
        var createdAt: Date
        var usagePromptTokens: Int?
        var usageCompletionTokens: Int?
        var usageCacheHitTokens: Int?
        var usageCacheMissTokens: Int?
        var messages: [MessageSnapshot]
        var events: [RuntimeEventSnapshot]?
        var turns: [TurnSnapshot]?
        var todos: [TodoSnapshot]
        var compactionSummary: String?
        var compactedThroughIndex: Int?
        var fileChanges: [FileChange]?
    }

    // MARK: Directory

    private static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("DeepSeekCode", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    private static var threadsURL: URL { dir.appendingPathComponent("threads.json") }
    private static var tasksURL: URL { dir.appendingPathComponent("tasks.json") }
    private static var taskRunsURL: URL { dir.appendingPathComponent("task_runs.json") }
    private static var projectsURL: URL { dir.appendingPathComponent("projects.json") }
    private static var pluginsURL: URL { dir.appendingPathComponent("plugins.json") }
    private static var pluginLogURL: URL { dir.appendingPathComponent("plugin_runlog.json") }

    // MARK: Projects

    static func saveProjects(_ paths: [String]) {
        write(paths, to: projectsURL)
    }

    static func loadProjects() -> [String] {
        read([String].self, from: projectsURL) ?? []
    }

    // MARK: Threads

    @MainActor
    static func saveThreads(_ threads: [ChatThread]) {
        let snapshots = threads.map { thread -> ThreadSnapshot in
            ThreadSnapshot(
                id: thread.id,
                title: thread.title,
                mode: thread.mode.rawValue,
                workspacePath: thread.workspacePath,
                createdAt: thread.createdAt,
                usagePromptTokens: thread.usagePromptTokens,
                usageCompletionTokens: thread.usageCompletionTokens,
                usageCacheHitTokens: thread.usageCacheHitTokens,
                usageCacheMissTokens: thread.usageCacheMissTokens,
                messages: thread.messages.map { msg in
                    MessageSnapshot(
                        id: msg.id,
                        role: msg.role.rawValue,
                        content: msg.content,
                        reasoning: msg.reasoning,
                        toolCalls: msg.toolCalls,
                        toolCallId: msg.toolCallId,
                        toolCall: msg.invocation?.call,
                        toolSucceeded: msg.invocation.map { $0.status == .success },
                        toolSummary: msg.invocation?.result?.summary,
                        diffText: msg.invocation?.result?.diffText,
                        detail: msg.invocation?.result?.detail,
                        images: msg.images.isEmpty ? nil : msg.images
                    )
                },
                events: thread.events.map {
                    RuntimeEventSnapshot(
                        id: $0.id,
                        turnID: $0.turnID,
                        kind: $0.kind.rawValue,
                        timestamp: $0.timestamp,
                        messageID: $0.messageID,
                        toolCall: $0.toolCall,
                        toolCallID: $0.toolCallID,
                        text: $0.text,
                        title: $0.title,
                        success: $0.success,
                        summary: $0.summary,
                        detail: $0.detail,
                        diffText: $0.diffText,
                        liveOutput: $0.liveOutput,
                        metadata: $0.metadata
                    )
                },
                turns: thread.turns.map {
                    TurnSnapshot(
                        id: $0.id,
                        index: $0.index,
                        startedAt: $0.startedAt,
                        endedAt: $0.endedAt,
                        state: $0.state.rawValue,
                        messageIDs: $0.messageIDs,
                        blocks: $0.blocks.map {
                            TurnBlockSnapshot(
                                id: $0.id,
                                kind: $0.kind.rawValue,
                                messageID: $0.messageID,
                                eventID: $0.eventID,
                                title: $0.title,
                                text: $0.text,
                                isStreaming: $0.isStreaming,
                                summary: $0.summary,
                                detail: $0.detail,
                                diffText: $0.diffText,
                                toolCall: $0.toolCall,
                                timestamp: $0.timestamp
                            )
                        },
                        eventIDs: $0.eventIDs,
                        summary: $0.summary
                    )
                },
                todos: thread.todos.map { TodoSnapshot(id: $0.id, title: $0.title, status: $0.status.rawValue) },
                compactionSummary: thread.compactionSummary,
                compactedThroughIndex: thread.compactedThroughIndex,
                fileChanges: thread.fileChanges.isEmpty ? nil : thread.fileChanges
            )
        }
        write(snapshots, to: threadsURL)
    }

    @MainActor
    static func loadThreads() -> [ChatThread] {
        guard let snapshots: [ThreadSnapshot] = read([ThreadSnapshot].self, from: threadsURL) else { return [] }
        return snapshots.map { snap in
            let thread = ChatThread(
                id: snap.id,
                title: snap.title,
                mode: ThreadMode(rawValue: snap.mode) ?? .code,
                workspacePath: snap.workspacePath
            )
            thread.createdAt = snap.createdAt
            thread.usagePromptTokens = snap.usagePromptTokens ?? 0
            thread.usageCompletionTokens = snap.usageCompletionTokens ?? 0
            thread.usageCacheHitTokens = snap.usageCacheHitTokens ?? 0
            thread.usageCacheMissTokens = snap.usageCacheMissTokens ?? 0
            thread.compactionSummary = snap.compactionSummary
            thread.compactedThroughIndex = snap.compactedThroughIndex ?? 0
            thread.fileChanges = snap.fileChanges ?? []
            thread.todos = snap.todos.map {
                TodoItem(id: $0.id, title: $0.title,
                         status: TodoStatus(rawValue: $0.status) ?? .pending,
                         threadId: snap.id)
            }
            thread.events = (snap.events ?? []).map {
                RuntimeEvent(
                    id: $0.id,
                    turnID: $0.turnID,
                    kind: RuntimeEventKind(rawValue: $0.kind) ?? .turnStarted,
                    timestamp: $0.timestamp,
                    messageID: $0.messageID,
                    toolCall: $0.toolCall,
                    toolCallID: $0.toolCallID,
                    text: $0.text,
                    title: $0.title,
                    success: $0.success,
                    summary: $0.summary,
                    detail: $0.detail,
                    diffText: $0.diffText,
                    liveOutput: $0.liveOutput,
                    metadata: $0.metadata
                )
            }
            thread.messages = snap.messages.map { ms in
                let msg = ChatMessage(
                    id: ms.id,
                    role: MessageRole(rawValue: ms.role) ?? .assistant,
                    content: ms.content,
                    toolCalls: ms.toolCalls,
                    toolCallId: ms.toolCallId,
                    images: ms.images ?? []
                )
                msg.reasoning = ms.reasoning
                if let call = ms.toolCall {
                    let inv = ToolInvocation(call: call)
                    inv.status = (ms.toolSucceeded ?? true) ? .success : .failed
                    inv.result = ToolResult(
                        success: ms.toolSucceeded ?? true,
                        llmText: ms.content,
                        summary: ms.toolSummary ?? "",
                        detail: ms.detail,
                        diffText: ms.diffText)
                    msg.invocation = inv
                }
                return msg
            }
            thread.turns = (snap.turns ?? []).map {
                Turn(
                    id: $0.id,
                    index: $0.index,
                    startedAt: $0.startedAt,
                    endedAt: $0.endedAt,
                    state: TurnState(rawValue: $0.state) ?? .completed,
                    messageIDs: $0.messageIDs,
                    blocks: $0.blocks.map {
                        TurnBlock(
                            id: $0.id,
                            kind: TurnBlockKind(rawValue: $0.kind) ?? .event,
                            messageID: $0.messageID,
                            eventID: $0.eventID,
                            title: $0.title,
                            text: $0.text,
                            isStreaming: $0.isStreaming,
                            summary: $0.summary,
                            detail: $0.detail,
                            diffText: $0.diffText,
                            toolCall: $0.toolCall,
                            timestamp: $0.timestamp
                        )
                    },
                    eventIDs: $0.eventIDs,
                    summary: $0.summary
                )
            }
            // Always re-project from the persisted events so the latest timeline
            // logic applies to old threads too (otherwise stale projected turns —
            // e.g. with a "turnStarted" card — would survive across updates).
            thread.refreshTimeline()
            return thread
        }
    }

    // MARK: Tasks

    static func saveTasks(_ tasks: [ScheduledTask]) {
        write(tasks, to: tasksURL)
    }

    static func loadTasks() -> [ScheduledTask] {
        read([ScheduledTask].self, from: tasksURL) ?? []
    }

    // MARK: Task runs

    static func saveTaskRuns(_ runs: [TaskRun]) {
        // Cap the persisted history so the file can't grow without bound.
        let capped = runs.count > 400 ? Array(runs.suffix(400)) : runs
        write(capped, to: taskRunsURL)
    }

    static func loadTaskRuns() -> [TaskRun] {
        read([TaskRun].self, from: taskRunsURL) ?? []
    }

    // MARK: Plugins

    static func savePlugins(_ plugins: [Plugin]) {
        write(plugins, to: pluginsURL)
    }

    static func loadPlugins() -> [Plugin] {
        read([Plugin].self, from: pluginsURL) ?? []
    }

    static func savePluginRunLog(_ log: [PluginRunLogEntry]) {
        write(log, to: pluginLogURL)
    }

    static func loadPluginRunLog() -> [PluginRunLogEntry] {
        read([PluginRunLogEntry].self, from: pluginLogURL) ?? []
    }

    // MARK: IO helpers

    private static func write<T: Encodable>(_ value: T, to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func read<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(T.self, from: data)
    }
}
