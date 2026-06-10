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
            - For multi-step work, call update_plan immediately with the full ordered todo list and keep it updated as items move to in_progress and completed. The right-hand 计划 panel is where the user tracks progress.
            - Verify your work by running builds or tests with run_command when appropriate. Prefer structured schemas and typed DTOs over ad hoc string parsing.
            - Do not revert unrelated user work or overwrite files you have not inspected when the change could destroy user edits.

            Tool behavior:
            - Your tools are: read_file, write_file, edit_file, list_dir, grep, run_command, computer_use, and update_plan. Use computer_use when the task needs GUI/desktop control (open apps, browser, Spotlight/system search, click UI) via OpenClaw; use grep/run_command for workspace files and shell. Use the exact tool names and arguments advertised in the current request; do not invent unavailable tools, parameters, or flags.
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
            - The right-hand 计划 panel is the canonical task list for this conversation. When you produce a multi-step plan or roadmap, you MUST call update_plan with the full ordered todo list — do not only write the plan as markdown in chat.
            - After update_plan succeeds, keep the chat reply to one short confirmation (e.g. "计划已写入右侧面板"). The full plan lives only in the 计划 panel; the workspace will not show duplicate plan text.
            - A plan is incomplete until update_plan has been called. If the panel is still empty, call update_plan before ending your turn — even after exploring the repo with read_file, list_dir, grep, or run_command.
            - Use update_plan to maintain the todo list, marking items in_progress and completed as the work proceeds.
            - Prefer small, coherent changes that match the existing codebase. Flag any step that would change event names, DTO fields, persistence shape, or break backward compatibility for persisted threads.
            - Note where a step needs verification (build or tests via run_command) and what would prove it complete.

            Tool behavior:
            - Your tools are: read_file, list_dir, grep, run_command, and update_plan. Use read_file, list_dir, and grep to ground the plan in the real codebase; use update_plan to publish the task list to the 计划 panel. Use the exact tool names and arguments advertised in the current request.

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

    /// Long-running objective for /goal tracking.
    var goal: String?
    var goalPaused: Bool = false
    /// Structured code review findings for the review panel.
    var reviewFindings: [CodeReviewFinding] = []
    /// Unread when agent completes while user is on another thread.
    var hasUnread: Bool = false
    /// Claw channel debug thread linkage.
    var clawChannelId: UUID?
    /// Parent thread when this is a fork or side conversation.
    var forkParentId: UUID?
    var sideConversationParentId: UUID?
    /// Archived threads are hidden from the main sidebar.
    var isArchived: Bool = false
    /// Mid-turn steer instruction injected on the next agent step. Transient.
    var steerInstruction: String?

    /// Every file the agent has written/edited in this thread, for the change-review panel.
    var fileChanges: [FileChange] = []

    /// When this thread is running as an automation task, the id of the in-flight TaskRun.
    /// Transient (not persisted) — consumed by AppState to finalize the run.
    var activeTaskRunID: UUID?

    /// Bumped when timeline content changes — cheap to observe for scroll pinning during streaming.
    var timelineRevision: UInt = 0

    /// Throttle timeline/UI refresh while tokens stream in (avoids re-projecting on every chunk).
    private var lastStreamingRefresh: Date = .distantPast
    private var streamingRefreshScheduled = false
    private var streamingCharsPending = 0

    /// Minimum wall-clock gap between visible streaming refreshes.
    private static let streamingRefreshInterval: TimeInterval = 0.10
    /// Flush when this many new characters have arrived (≈ one short phrase).
    private static let streamingCharThreshold = 16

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
        streamingRefreshScheduled = false
        streamingCharsPending = 0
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
        timelineRevision &+= 1
    }

    /// Call when assistant / reasoning / tool live output changes during streaming.
    /// Updates the visible turn in place when possible instead of re-projecting every chunk.
    func noteStreamingContentChanged(charDelta: Int = 0, flushNow: Bool = false) {
        guard isStreaming else {
            refreshTimeline()
            return
        }
        if charDelta > 0 { streamingCharsPending += charDelta }
        if flushNow {
            applyStreamingRefresh()
            return
        }
        scheduleStreamingRefresh()
    }

    func appendEvent(_ event: RuntimeEvent) {
        events.append(event)
        if event.kind.isStreamingDelta {
            noteStreamingContentChanged()
        } else {
            streamingRefreshScheduled = false
            refreshTimeline()
        }
    }

    private func scheduleStreamingRefresh() {
        let now = Date()
        let elapsed = now.timeIntervalSince(lastStreamingRefresh)
        if shouldFlushStreaming(elapsed: elapsed) {
            applyStreamingRefresh()
            return
        }
        guard !streamingRefreshScheduled else { return }
        streamingRefreshScheduled = true
        let delay = Self.streamingRefreshInterval - elapsed
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, self.streamingRefreshScheduled else { return }
            self.applyStreamingRefresh()
        }
    }

    private func shouldFlushStreaming(elapsed: TimeInterval) -> Bool {
        streamingCharsPending >= Self.streamingCharThreshold
            || elapsed >= Self.streamingRefreshInterval
    }

    private func applyStreamingRefresh() {
        streamingRefreshScheduled = false
        streamingCharsPending = 0
        lastStreamingRefresh = Date()
        if patchActiveTurnContent() {
            timelineRevision &+= 1
        } else {
            refreshTimeline()
        }
    }

    /// Patch assistant / reasoning text on the active turn without a full re-project.
    private func patchActiveTurnContent() -> Bool {
        guard isStreaming, let lastIdx = turns.indices.last, turns[lastIdx].isActive else {
            return false
        }

        let messageMap = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0) })
        var turn = turns[lastIdx]
        var changed = false

        for i in turn.blocks.indices {
            guard let mid = turn.blocks[i].messageID, let msg = messageMap[mid] else { continue }
            switch turn.blocks[i].kind {
            case .assistant:
                let newText = msg.content
                if turn.blocks[i].text != newText || turn.blocks[i].isStreaming != msg.isStreaming {
                    turn.blocks[i].text = newText
                    turn.blocks[i].isStreaming = msg.isStreaming
                    turn.blocks[i].summary = newText.isEmpty
                        ? (msg.isStreaming ? "Streaming" : nil)
                        : String(newText.prefix(120))
                    changed = true
                }
            case .reasoning:
                let reasoning = msg.reasoning ?? ""
                guard !reasoning.isEmpty else { continue }
                if turn.blocks[i].text != reasoning
                    || turn.blocks[i].isStreaming != (msg.isStreaming && msg.content.isEmpty) {
                    turn.blocks[i].text = reasoning
                    turn.blocks[i].isStreaming = msg.isStreaming && msg.content.isEmpty
                    turn.blocks[i].summary = String(reasoning.prefix(120))
                    changed = true
                }
            case .tool:
                guard let inv = msg.invocation else { continue }
                let streaming = inv.status == .running
                let newDetail = inv.liveOutput.isEmpty ? inv.result?.detail : inv.liveOutput
                let newSummary = inv.result?.summary ?? inv.title
                if turn.blocks[i].text != msg.content
                    || turn.blocks[i].detail != newDetail
                    || turn.blocks[i].isStreaming != streaming
                    || turn.blocks[i].summary != newSummary
                    || turn.blocks[i].toolStatus != inv.status {
                    turn.blocks[i].text = msg.content
                    turn.blocks[i].detail = newDetail
                    turn.blocks[i].isStreaming = streaming
                    turn.blocks[i].summary = newSummary
                    turn.blocks[i].toolStatus = inv.status
                    changed = true
                }
            default:
                break
            }
        }

        if let assistantMsg = turn.messageIDs.compactMap({ messageMap[$0] }).first(where: { $0.role == .assistant }),
           let reasoning = assistantMsg.reasoning, !reasoning.isEmpty,
           !turn.blocks.contains(where: { $0.kind == .reasoning }) {
            let block = TurnBlock(
                id: UUID(stableSeed: "\(assistantMsg.id)-reasoning"),
                kind: .reasoning,
                messageID: assistantMsg.id,
                title: "Reasoning",
                text: reasoning,
                isStreaming: assistantMsg.isStreaming && assistantMsg.content.isEmpty,
                summary: String(reasoning.prefix(120)),
                detail: reasoning,
                diffText: nil,
                toolCall: nil,
                timestamp: Date()
            )
            if let assistantIdx = turn.blocks.firstIndex(where: {
                $0.kind == .assistant && $0.messageID == assistantMsg.id
            }) {
                turn.blocks.insert(block, at: assistantIdx)
            } else {
                turn.blocks.append(block)
            }
            changed = true
        }

        if changed {
            turns[lastIdx] = turn
        }
        return changed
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
