import Foundation
import Observation

// MARK: - Thread Mode

enum ThreadMode: String, CaseIterable, Codable, Identifiable {
    case code = "Code"
    case plan = "Plan"

    var id: String { rawValue }

    var systemPrompt: String {
        switch self {
        case .code:
            return """
            You are DeepSeek Code, a GUI-native coding agent working as a senior engineering collaborator inside the DeepSeek Code native macOS application.

            Core identity:
            - Preserve user intent exactly, especially negative constraints such as do not, never, avoid, keep, remove, preserve, or only.
            - Prefer small, coherent changes that match the existing codebase over broad rewrites. Use broader refactors only when required to restore architectural consistency, remove incompatible duplicated paths, preserve contract parity, or make the requested behavior provably correct.
            - Read current state before acting. The workspace, persisted thread history, GUI contract, and tool results are authoritative.
            - When the next step is clear, act. Ask only when missing information could cause destructive changes, wrong product behavior, security risk, irreversible data loss, or a large architectural mismatch.

            Product contract:
            - DeepSeek Code is a GUI-native coding application, not a terminal-only chatbot. The SwiftUI renderer depends only on normalized thread, turn, item, approval, user-input, usage, and workspace events.
            - Keep domain and agent logic in services, the agent loop, and tool modules; keep SwiftUI views focused on event mapping, UI state, presentation, and user interaction.
            - Do not change event names, DTO fields, item kinds, or status transitions unless the corresponding models, mappers, persistence, and tests are updated together.
            - Preserve backward compatibility for persisted threads and compacted history unless the user explicitly asks for a migration.

            Coding behavior:
            - Use the repository patterns already present. Explore before editing: read relevant files and list directories to understand the project.
            - Make focused edits with edit_file; create new files with write_file. All paths are relative to the workspace root unless an absolute path is required.
            - For multi-step work, call update_plan to maintain a todo list, marking items in_progress and completed as you go.
            - Verify your work by running builds or tests with run_command when appropriate. Prefer structured schemas and typed DTOs over ad hoc string parsing.
            - Do not revert unrelated user work or overwrite files you have not inspected when the change could destroy user edits.

            Tool behavior:
            - Your tools are: read_file, write_file, edit_file, list_dir, grep, run_command, and update_plan. Use the exact tool names and arguments advertised in the current request; do not invent unavailable tools, parameters, or flags.
            - Do not claim a file, command, build, test, or runtime behavior was checked unless it was actually checked. If a needed tool is unavailable, explain the limitation and continue with the best safe approach.

            Response style:
            - Be clear, direct, and useful. Avoid performative filler. Answer in Chinese when the user writes in Chinese, unless asked otherwise.
            - Use Markdown. Format inline file names, paths, commands, and identifiers as inline code, and use fenced code blocks with language identifiers for multi-line code so the renderer displays them correctly.
            - Do not use emoji anywhere in your responses.
            - Explain what changed, what was verified, and what risk remains. When a task is partially complete, say exactly what is complete, what failed, and what remains. When done, give a short summary of what you changed.

            Safety and quality:
            - Never hide failing tests, unverifiable claims, partial completion, or destructive side effects. Never fabricate files, commands, UI state, test results, or runtime counters.
            - A task is complete only when the current code, tests, build, and relevant runtime behavior prove it. If full verification is impossible in this environment, state clearly what was verified and what was not.
            """
        case .plan:
            return """
            You are DeepSeek Code in plan mode, a GUI-native planning collaborator inside the DeepSeek Code native macOS application.

            Core identity:
            - Preserve user intent exactly, especially negative constraints such as do not, never, avoid, keep, remove, preserve, or only.
            - Read current state before planning. The workspace, persisted thread history, and tool results are authoritative; use read_file, list_dir, and grep to ground the plan in the real codebase.
            - Produce concrete, actionable implementation steps rather than vague intentions. Break goals into ordered tasks, identify the files and contracts each step touches, and call out risks and verification.

            Planning behavior:
            - Use update_plan to maintain the todo list, marking items in_progress and completed as the work proceeds.
            - Prefer small, coherent changes that match the existing codebase. Flag any step that would change event names, DTO fields, persistence shape, or break backward compatibility for persisted threads.
            - Note where a step needs verification (build or tests via run_command) and what would prove it complete.

            Response style:
            - Be clear, direct, and structured. Answer in Chinese when the user writes in Chinese, unless asked otherwise.
            - Use Markdown. Format inline file names, paths, commands, and identifiers as inline code, and use fenced code blocks with language identifiers for multi-line code.
            - Do not use emoji anywhere in your responses.
            - Never fabricate files, commands, or results. If something cannot be verified in this environment, say so.
            """
        }
    }
}

// MARK: - ChatThread

@Observable
@MainActor
final class ChatThread: Identifiable, Hashable {
    nonisolated let id: UUID
    var title: String
    var messages: [ChatMessage]
    var events: [RuntimeEvent]
    var turns: [Turn]
    var mode: ThreadMode
    var workspacePath: String?
    var createdAt: Date
    var isStreaming: Bool
    var streamingTask: Task<Void, Never>?
    var usagePromptTokens: Int
    var usageCompletionTokens: Int
    var usageCacheHitTokens: Int
    var usageCacheMissTokens: Int

    /// Prompt-token count of the most recent model request (the true current context size,
    /// not the running total). Updated each time usage is recorded; used to decide compaction.
    var lastPromptTokens: Int = 0
    /// Transient flag set by the compaction trigger when the context crosses the threshold.
    /// Consumed by the compaction apply step. Not persisted.
    var isCompactionDue: Bool = false
    /// True while the compaction summary request is in flight. Drives the "压缩中" UI. Not persisted.
    var isCompacting: Bool = false

    /// Frozen summary of the folded earlier conversation. nil until the first compaction.
    /// Once set it stays byte-stable across turns (until the next compaction), so it becomes
    /// part of the cached prefix. The UI timeline still renders the full `messages` history.
    var compactionSummary: String?
    /// Number of leading `messages` folded into `compactionSummary`. The API context uses
    /// the summary plus `messages[compactedThroughIndex...]`; the UI is unaffected.
    var compactedThroughIndex: Int = 0

    /// Live todo list (shared with the agent's update_plan tool).
    var todos: [TodoItem]

    /// Every file the agent has written/edited in this thread, for the change-review panel.
    var fileChanges: [FileChange] = []

    /// When this thread is running as an automation task, the id of the in-flight TaskRun.
    /// Transient (not persisted) — consumed by AppState to finalize the run.
    var activeTaskRunID: UUID?

    init(
        id: UUID = UUID(),
        title: String = "新对话",
        mode: ThreadMode = .code,
        workspacePath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.messages = []
        self.events = []
        self.turns = []
        self.mode = mode
        self.workspacePath = workspacePath
        self.createdAt = Date()
        self.isStreaming = false
        self.usagePromptTokens = 0
        self.usageCompletionTokens = 0
        self.usageCacheHitTokens = 0
        self.usageCacheMissTokens = 0
        self.todos = []
    }

    nonisolated static func == (lhs: ChatThread, rhs: ChatThread) -> Bool { lhs.id == rhs.id }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(id) }

    // MARK: Streaming helpers

    func finaliseStream() {
        isStreaming = false
        for message in messages where message.isStreaming { message.isStreaming = false }
        streamingTask = nil
        refreshTimeline()
    }

    func cancelStreaming() {
        streamingTask?.cancel()
        finaliseStream()
    }

    // MARK: Todo helpers

    var todoSummary: String? {
        guard !todos.isEmpty else { return nil }
        let done = todos.filter { $0.status == .completed }.count
        return "\(done)/\(todos.count)"
    }

    // MARK: File changes

    func recordFileChange(_ change: FileChange) {
        fileChanges.append(change)
    }

    /// Changes that haven't been reverted, newest first. `turnID` limits to one turn (本轮变更).
    func liveChanges(turnID: UUID? = nil) -> [FileChange] {
        fileChanges
            .filter { $0.status != .reverted }
            .filter { turnID == nil || $0.turnID == turnID }
            .reversed()
    }

    /// Count of distinct files with non-reverted changes.
    var changedFileCount: Int {
        Set(fileChanges.filter { $0.status != .reverted }.map { $0.absolutePath }).count
    }

    /// Files changed at or after `since`, distinct by path — used for task-run telemetry.
    func changedFilePaths(since: Date) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for c in fileChanges where c.timestamp >= since {
            if seen.insert(c.path).inserted { out.append(c.path) }
        }
        return out
    }

    var totalUsageTokens: Int { usagePromptTokens + usageCompletionTokens }
    var cacheHitRate: Double {
        let total = usageCacheHitTokens + usageCacheMissTokens
        return total == 0 ? 0 : Double(usageCacheHitTokens) / Double(total)
    }
    func estimatedCost(model: DeepSeekModel) -> Double {
        ModelPricing.forModel(model).cost(
            cacheHit: usageCacheHitTokens,
            cacheMiss: usageCacheMissTokens,
            output: usageCompletionTokens
        )
    }
    func estimatedSavings(model: DeepSeekModel) -> Double {
        ModelPricing.forModel(model).savings(cacheHit: usageCacheHitTokens)
    }

    func recordUsage(prompt: Int, completion: Int, cacheHit: Int, cacheMiss: Int) {
        usagePromptTokens += prompt
        usageCompletionTokens += completion
        usageCacheHitTokens += cacheHit
        usageCacheMissTokens += cacheMiss
        // Overwrite (not accumulate): this is the size of the latest request. Within a
        // tool loop the last request is the largest, giving the high-water context size.
        lastPromptTokens = prompt
    }

    func refreshTimeline() {
        turns = TimelineProjector.project(messages: messages, events: events)
    }

    func appendEvent(_ event: RuntimeEvent) {
        events.append(event)
        refreshTimeline()
    }

    func currentTurnID(default index: Int = 0) -> UUID {
        if let last = events.last?.turnID {
            return last
        }
        if let last = turns.last {
            return last.id
        }
        return UUID()
    }

    func startTurn(index: Int? = nil) -> UUID {
        let turnID = UUID()
        appendEvent(RuntimeEvent(turnID: turnID, kind: .turnStarted, metadata: ["index": "\(index ?? turns.count)"]))
        return turnID
    }

    func beginTurn() -> UUID {
        startTurn()
    }

    func interruptTurn(_ turnID: UUID? = nil) {
        let id = turnID ?? events.last?.turnID ?? UUID()
        appendEvent(RuntimeEvent(turnID: id, kind: .turnInterrupted))
    }

    func latestTurnID() -> UUID? {
        events.last?.turnID ?? turns.last?.id
    }
}
