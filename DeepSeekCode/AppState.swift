import SwiftUI
import Observation
import AppKit

// MARK: - Approval

enum ApprovalDecision { case approve, approveAlways, deny }

/// Usage snapshot taken when a task run starts, so the run reports only its own delta.
struct TaskRunBaseline {
    var prompt: Int
    var completion: Int
    var cacheHit: Int
    var cacheMiss: Int
    var startedAt: Date
}

// MARK: - AppState

@Observable
@MainActor
final class AppState {

    // MARK: Threads

    var threads: [ChatThread] = []
    var selectedThreadId: UUID?

    /// Persisted project folders, including ones that have no conversations yet.
    var projectPaths: [String] = []

    /// Right-hand plan/tasks panel visibility (toggled from the toolbar).
    var showPlanPanel: Bool = false
    /// Right-hand "本轮变更" change-review panel visibility (mutually exclusive with the plan panel).
    var showChangesPanel: Bool = false
    /// Settings page visibility in the main detail column.
    var showSettingsPanel: Bool = false
    /// Plugins management page visibility (full-window, like settings).
    var showPluginsPanel: Bool = false
    /// Left sidebar visibility (toggled from the single toolbar control).
    var showSidebar: Bool = true

    // MARK: Schedule

    var scheduledTasks: [ScheduledTask] = []
    /// Automation task run history, newest-last. Persisted.
    var taskRuns: [TaskRun] = []

    // MARK: Agent config

    let agentSettings = AgentSettings()
    let usageStore = UsageStore()
    let pluginManager = PluginManager()
    @ObservationIgnored private let runner = AgentRunner()
    @ObservationIgnored private let scheduleEngine = ScheduleEngine()
    @ObservationIgnored private let toolHost = LocalToolHost()
    @ObservationIgnored private var readTracker = ReadTracker()

    /// Tools the user chose to "always allow" for this session.
    @ObservationIgnored private var sessionAutoApprove: Set<ToolKind> = []
    @ObservationIgnored private var pendingApprovals: [UUID: CheckedContinuation<Bool, Never>] = [:]

    /// Per-run usage baselines, so a finished task run can report only its own token delta.
    @ObservationIgnored private var taskRunBaselines: [UUID: TaskRunBaseline] = [:]

    // MARK: Settings (persisted)

    /// Keychain account under which the DeepSeek API key is stored.
    static let apiKeyAccount = "deepseek_api_key"

    /// API key, stored securely in the system keychain (never in UserDefaults).
    var apiKey: String {
        get { Keychain.read(Self.apiKeyAccount) ?? "" }
        set { Keychain.save(newValue, account: Self.apiKeyAccount) }
    }

    /// One-time migration: move any API key previously stored as plaintext in
    /// UserDefaults into the keychain, then scrub the old value.
    private static func migrateAPIKeyToKeychainIfNeeded() {
        let legacyKey = "ds_apiKey"
        guard let legacy = UserDefaults.standard.string(forKey: legacyKey), !legacy.isEmpty else { return }
        if Keychain.read(apiKeyAccount) == nil {
            Keychain.save(legacy, account: apiKeyAccount)
        }
        UserDefaults.standard.removeObject(forKey: legacyKey)
    }

    var selectedModel: DeepSeekModel {
        get {
            let raw = UserDefaults.standard.string(forKey: "ds_model") ?? DeepSeekModel.flash.rawValue
            if let model = DeepSeekModel(rawValue: raw) {
                return model
            }
            // Migrate any previously persisted model identifiers to the V4 models.
            switch raw {
            case "deepseek-v4-flash", "deepseek-chat": return .flash
            case "deepseek-v4-pro", "deepseek-reasoner": return .pro
            default: return .flash
            }
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "ds_model") }
    }

    // MARK: Init

    init() {
        Self.migrateAPIKeyToKeychainIfNeeded()
        threads = Persistence.loadThreads()
        scheduledTasks = Persistence.loadTasks()
        taskRuns = Persistence.loadTaskRuns()
        projectPaths = Persistence.loadProjects()
        selectedThreadId = threads.first?.id
        scheduleEngine.start { [weak self] task in
            self?.runScheduledTask(task)
        } tasks: { [weak self] in
            self?.scheduledTasks ?? []
        }
    }

    // MARK: Computed

    var selectedThread: ChatThread? {
        threads.first { $0.id == selectedThreadId }
    }

    // MARK: - Thread actions

    @discardableResult
    func newThread(mode: ThreadMode = .code, workspacePath: String? = nil) -> ChatThread {
        let thread = ChatThread(mode: mode, workspacePath: workspacePath ?? selectedThread?.workspacePath)
        threads.insert(thread, at: 0)
        selectedThreadId = thread.id
        usageStore.incrementSession()
        persist()
        return thread
    }

    func deleteThread(_ thread: ChatThread) {
        thread.cancelStreaming()
        threads.removeAll { $0.id == thread.id }
        if selectedThreadId == thread.id {
            selectedThreadId = threads.first?.id
        }
        persist()
    }

    func setWorkspace(_ path: String?, for thread: ChatThread) {
        thread.workspacePath = path
        if let path, !path.isEmpty, !projectPaths.contains(path) {
            projectPaths.insert(path, at: 0)
            persistProjects()
        }
        persist()
    }

    // MARK: - Projects

    /// Every project folder to show in the sidebar: persisted projects first, then
    /// any folder referenced by a thread. De-duplicated, order preserved.
    var allProjectPaths: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for path in projectPaths where !path.isEmpty {
            if seen.insert(path).inserted { ordered.append(path) }
        }
        for thread in threads {
            if let path = thread.workspacePath, !path.isEmpty, seen.insert(path).inserted {
                ordered.append(path)
            }
        }
        return ordered
    }

    /// Present a folder picker and register the chosen folder as a project.
    func addProject() {
        guard let path = WorkspaceAccess.pickFolder() else { return }
        if !projectPaths.contains(path) {
            projectPaths.insert(path, at: 0)
            persistProjects()
        }
    }

    /// Remove a project from the sidebar list. Threads keep their workspace.
    func removeProject(_ path: String) {
        projectPaths.removeAll { $0 == path }
        persistProjects()
    }

    /// Start a new conversation that belongs to the given project folder.
    @discardableResult
    func newThreadInProject(_ path: String, mode: ThreadMode = .code) -> ChatThread {
        if !projectPaths.contains(path) {
            projectPaths.insert(path, at: 0)
            persistProjects()
        }
        showSettingsPanel = false
        return newThread(mode: mode, workspacePath: path)
    }

    func persistProjects() {
        Persistence.saveProjects(projectPaths)
    }

    // MARK: - Sending / agent loop

    func sendMessage(_ text: String, attachments: [ComposerAttachment] = [], in thread: ChatThread) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty, !thread.isStreaming else { return }

        // Inline file references into the message; collect images for the API.
        var content = trimmed
        var images: [MessageImage] = []
        for attachment in attachments {
            switch attachment {
            case .file(let path):
                if let fileText = try? String(contentsOfFile: path, encoding: .utf8) {
                    let name = (path as NSString).lastPathComponent
                    content += "\n\n引用文件 `\(name)`：\n```\n\(fileText.prefix(8000))\n```"
                }
            case .image(_, let data, let name):
                let mime = name.lowercased().hasSuffix(".png") ? "image/png" : "image/jpeg"
                images.append(MessageImage(base64: data.base64EncodedString(), mime: mime, name: name))
            }
        }

        let userMsg = ChatMessage(role: .user, content: content, images: images)
        thread.messages.append(userMsg)
        thread.refreshTimeline()
        usageStore.incrementMessage()

        if thread.title == "新对话" || thread.title == "New Chat" || thread.messages.filter({ $0.role == .user }).count == 1 {
            let titleSource = trimmed.isEmpty ? (attachments.first?.displayName ?? "新对话") : trimmed
            let preview = titleSource.prefix(40)
            thread.title = preview.count < titleSource.count ? "\(preview)…" : String(preview)
        }

        thread.streamingTask = Task { [weak self, weak thread] in
            guard let self, let thread else { return }
            self.readTracker.reset()
            await self.runner.run(thread: thread, appState: self, toolHost: self.toolHost, readTracker: self.readTracker)
            self.finalizeTaskRunIfNeeded(thread)
            self.persist()
        }
    }

    func cancelStreaming(in thread: ChatThread) {
        // Resolve any outstanding approvals as denial so the loop can unwind.
        for (_, cont) in pendingApprovals { cont.resume(returning: false) }
        pendingApprovals.removeAll()
        thread.cancelStreaming()
    }

    func sessionAutoApproves(_ kind: ToolKind?) -> Bool {
        guard let kind else { return false }
        return sessionAutoApprove.contains(kind)
    }

    /// Tools the user chose to "always allow" for this session (for ToolHost policy).
    func sessionAutoApprovedKinds() -> Set<ToolKind> {
        sessionAutoApprove
    }

    func currentTurnID(for thread: ChatThread) -> UUID {
        thread.latestTurnID() ?? UUID()
    }

    func interruptThread(_ thread: ChatThread) {
        thread.interruptTurn()
        cancelStreaming(in: thread)
        persist()
    }

    func forkThread(_ thread: ChatThread) -> ChatThread {
        let fork = ChatThread(title: "\(thread.title) (fork)", mode: thread.mode, workspacePath: thread.workspacePath)
        fork.messages = thread.messages
        fork.events = thread.events
        fork.turns = thread.turns
        fork.todos = thread.todos
        threads.insert(fork, at: 0)
        selectedThreadId = fork.id
        persist()
        return fork
    }

    func archiveThread(_ thread: ChatThread) {
        thread.interruptTurn()
        thread.cancelStreaming()
        threads.removeAll { $0.id == thread.id }
        if selectedThreadId == thread.id {
            selectedThreadId = threads.first?.id
        }
        persist()
    }

    // MARK: - API message assembly

    func buildAPIMessages(for thread: ChatThread) -> [APIMessage] {
        var result: [APIMessage] = []

        // ── Cached prefix ───────────────────────────────────────────────────────────
        // System prompt + static execution rules. Byte-stable across every turn AND every
        // conversation, so DeepSeek's prefix cache reuses it. No per-turn facts here.
        result.append(APIMessage(role: "system", content: thread.mode.systemPrompt))
        result.append(APIMessage(role: "system", content: Self.executionRules))
        // Frozen compaction summary: replaces the folded earlier history. Stable until the next
        // compaction, so it joins the cached prefix while the verbatim tail grows append-only.
        if let summary = thread.compactionSummary, !summary.isEmpty {
            result.append(APIMessage(
                role: "system",
                content: "Summary of earlier conversation (compacted to save context):\n\n\(summary)"))
        }

        // ── Append-only conversation body ───────────────────────────────────────────
        // Every retained message is emitted verbatim, in order, with byte-stable content. Nothing
        // is rewritten between turns, so each new turn's request shares the ENTIRE prior history as
        // a cache prefix and only the freshly appended tail is a cache miss. (Previously the runtime
        // facts were prepended to the latest user message; because "latest" moves forward each turn,
        // that mutated an early-prefix message every turn and reduced the cross-turn cache hit to
        // just the system prompt. Facts now ride the trailing suffix below instead.)
        let tailStart = min(max(thread.compactedThroughIndex, 0), thread.messages.count)
        for message in thread.messages[tailStart...] {
            switch message.role {
            case .system:
                continue
            case .user:
                let urls = message.images.isEmpty ? nil : message.images.map { $0.dataURL }
                result.append(APIMessage(role: "user", content: message.content, imageURLs: urls))
            case .assistant:
                if message.content.isEmpty && message.toolCalls.isEmpty { continue }
                let apiCalls = message.toolCalls.map {
                    APIToolCall(id: $0.id, name: $0.name, arguments: $0.arguments)
                }
                result.append(APIMessage(
                    role: "assistant",
                    content: message.content.isEmpty ? nil : message.content,
                    toolCalls: apiCalls.isEmpty ? nil : apiCalls))
            case .tool:
                result.append(APIMessage(
                    role: "tool",
                    content: message.content.isEmpty ? "(no output)" : message.content,
                    toolCallId: message.toolCallId))
            }
        }

        // ── Variable suffix ─────────────────────────────────────────────────────────
        // Per-turn runtime facts (workspace, mode, permissions) ride as a single trailing system
        // message — the only part recomputed each turn. Because it sits AFTER the whole body,
        // changing any setting mid-conversation costs ~one block of miss tokens and never
        // invalidates the cached prefix or the append-only body.
        result.append(APIMessage(role: "system", content: runtimeFacts(for: thread)))
        return result
    }

    /// Static execution guidance. Byte-stable across every request AND every conversation, so it
    /// stays in DeepSeek's cached prefix (system prompt + these rules). Contains no per-turn facts —
    /// those live in `runtimeFacts`, appended as a trailing system message (the variable suffix).
    static let executionRules = """
    Execution rules:
    - Treat the user request, workspace state, and tool results as mutable runtime facts. The current turn's runtime context (mode, workspace root, permission mode, approval policy, reasoning effort) is provided in the latest user message; do not assume it stays constant across turns.
    - Inspect the repository with read_file, list_dir, and grep before editing when the change depends on current code. Do not assume files, symbols, or UI state exist unless verified through tools or already shown in the conversation.
    - Keep changes local and coherent unless the user explicitly asks for a broader refactor. Preserve unrelated user work and edit the smallest set of files that correctly implements the request.
    - If you change a contract shared by the models and the SwiftUI views or mappers, update both sides and the affected tests together.
    - If you change agent runtime behavior, check the agent loop, tool handling, event mapping, usage telemetry, and persistence impact where relevant.
    - If you cannot run a build or tests in this environment, say so and state the exact verification gap.

    Output expectations:
    - Implementation: summarize changed files, behavior changed, verification performed, and remaining risk.
    - Debugging: identify the likely cause, the evidence, the fix, and the verification path.
    - Planning: provide concrete steps mapped to files, modules, and tests.
    - Writing: produce directly usable text in the requested language and style.
    """

    /// Minimal per-turn facts that genuinely vary (workspace, mode, permissions). Appended as a
    /// single trailing system message — the variable suffix — so changing any of them never
    /// invalidates the cached prefix (system prompt + static rules + summary + the append-only body).
    /// The tool list is intentionally omitted: tools are already advertised via the API `tools`
    /// field and named in the system prompt.
    func runtimeFacts(for thread: ChatThread) -> String {
        let workspaceLine: String
        if let ws = thread.workspacePath, !ws.isEmpty {
            workspaceLine = "- Workspace root: \(ws)"
        } else {
            workspaceLine = "- Workspace root: none. No folder is set yet. If the user asks for file operations, tell them to pick a workspace folder first."
        }

        return """
        [Runtime context for this turn — mutable; do not assume it stays constant across turns]
        - Mode: \(thread.mode.rawValue)
        - Host platform: macOS (native SwiftUI app)
        \(workspaceLine)
        - Permission mode: \(agentSettings.permissionMode.rawValue)
        - Approval policy: \(agentSettings.approvalPolicy.rawValue)
        - Reasoning effort: \(agentSettings.reasoningEffort.rawValue)
        """
    }

    // MARK: - Compaction

    /// Summarizer instruction used to compact a long conversation so the task can continue
    /// with less context. Kept stable so a compaction request can reuse the agent's cached prefix.
    static let compactionInstruction = """
    You are compacting a DeepSeek Code conversation so the task can continue with less context. The stable system prompt above is unchanged; do not rewrite, reorder, or duplicate it. Produce only the summary described below.

    Write a compact but operational summary so the next turn can continue without losing important state.

    The summary must include:
    - User objective: the concrete goal the user is trying to achieve.
    - Hard constraints: especially negative constraints such as do not, never, avoid, keep, preserve, remove, only, must, or no.
    - Decisions already made: architecture, SwiftUI and UI, runtime, provider, cache, or persistence decisions.
    - Current repository facts: files inspected, symbols found, event names, item kinds, tests, commands, and relevant code behavior.
    - Changes already made: exact files changed and what changed in each.
    - Verification status: builds, tests, commands, manual checks, runtime checks, and their results.
    - Failures or blockers: failing tests, errors, missing tools, ambiguous requirements, unavailable files, or unverified assumptions.
    - Remaining tasks: the next concrete steps, ordered.
    - User preferences: language, tone, UI style, naming, and formatting preferences relevant to this task.
    - Tool evidence: important tool results that must stay available after compaction.

    Do not include:
    - Large code blocks unless the exact code is necessary to continue.
    - Unstable timestamps unless they are required for the task.
    - Redundant chat filler or speculation presented as fact.
    - Secret values, API keys, tokens, credentials, or private environment data.

    When uncertain, say what is uncertain and why. When a claim depends on a tool result, name the file, command, or result that supports it. Keep the output concise, factual, and directly useful for resuming the task.
    """

    /// Q1 trigger: true when the most recent request's context size crosses the configured
    /// fraction of the model window. Token-based (not message-count) and evaluated only between
    /// turns, so compaction runs as rarely and as late as possible to preserve the cache prefix.
    func shouldCompact(_ thread: ChatThread) -> Bool {
        let window = agentSettings.compactionContextTokens
        guard window > 0, thread.lastPromptTokens > 0 else { return false }
        let threshold = Double(window) * agentSettings.compactionThresholdRatio
        return Double(thread.lastPromptTokens) >= threshold
    }

    /// Evaluated at the end of a turn. Flags the thread when compaction is due; the apply step
    /// (`AgentRunner.performCompaction`) consumes `isCompactionDue` and runs automatically.
    func compactIfNeeded(_ thread: ChatThread) {
        guard shouldCompact(thread) else { return }
        thread.isCompactionDue = true
    }

    /// The index in `thread.messages` where the verbatim recent tail should begin. Keeps whole
    /// turns intact (the boundary lands on a user message) so a tool result is never orphaned
    /// from its preceding tool call. Returns nil when there is not enough new history to fold.
    func compactionBoundary(for thread: ChatThread) -> Int? {
        let keep = max(2, agentSettings.compactionKeepRecentMessages)
        let start = max(thread.compactedThroughIndex, 0)
        let count = thread.messages.count
        guard count - start > keep else { return nil }
        var boundary = count - keep
        while boundary > start, thread.messages[boundary].role != .user {
            boundary -= 1
        }
        return boundary > start ? boundary : nil
    }

    /// Builds the request that folds `messages` (and any `priorSummary`) into a fresh summary.
    /// Pure and side-effect free. Reuses the stable system prompt as the first message so the
    /// compaction request shares cached bytes with the main agent.
    func buildCompactionMessages(folding messages: ArraySlice<ChatMessage>,
                                 priorSummary: String?,
                                 mode: ThreadMode) -> [APIMessage] {
        var result: [APIMessage] = []
        result.append(APIMessage(role: "system", content: mode.systemPrompt))
        result.append(APIMessage(role: "system", content: Self.compactionInstruction))

        var transcript = ""
        if let priorSummary, !priorSummary.isEmpty {
            transcript += "Previous summary of earlier conversation:\n\(priorSummary)\n\n---\n\n"
        }
        transcript += messages.compactMap { message -> String? in
            switch message.role {
            case .system:
                return nil
            case .user:
                return message.content.isEmpty ? nil : "User: \(message.content)"
            case .assistant:
                var parts: [String] = []
                if !message.content.isEmpty { parts.append("Assistant: \(message.content)") }
                for call in message.toolCalls {
                    parts.append("Assistant tool call: \(call.name) \(call.arguments)")
                }
                return parts.isEmpty ? nil : parts.joined(separator: "\n")
            case .tool:
                let out = message.content.isEmpty ? "(no output)" : message.content
                return "Tool result: \(out)"
            }
        }.joined(separator: "\n\n")

        result.append(APIMessage(role: "user", content: "Conversation to compact:\n\n\(transcript)"))
        return result
    }

    // MARK: - Approvals

    func requiresApproval(for call: ToolCall) -> Bool {
        guard let kind = call.kind else { return true }

        // run_command is gated by command *risk*, not the blanket "is mutating" rule.
        if kind == .runCommand {
            let risk = CommandSafety.classify(call.string("command"))
            // Destructive commands always pause for approval — they intentionally
            // ignore both auto-approve and any session "always allow".
            if risk == .dangerous { return true }
            if sessionAutoApprove.contains(kind) { return false }
            switch agentSettings.approvalPolicy {
            case .autoApprove:  return false            // safe + unknown auto-run
            case .approveEdits: return risk != .safe    // only recognised-safe auto-runs
            case .approveAll:   return true
            }
        }

        if sessionAutoApprove.contains(kind) { return false }
        switch agentSettings.approvalPolicy {
        case .autoApprove:  return false
        case .approveEdits: return kind.isMutating
        case .approveAll:   return true
        }
    }

    func requestApproval(_ invocation: ToolInvocation) async -> Bool {
        await withCheckedContinuation { continuation in
            pendingApprovals[invocation.id] = continuation
        }
    }

    func respond(to invocation: ToolInvocation, decision: ApprovalDecision) {
        guard let continuation = pendingApprovals.removeValue(forKey: invocation.id) else { return }
        if decision == .approveAlways, let kind = invocation.kind {
            sessionAutoApprove.insert(kind)
        }
        continuation.resume(returning: decision != .deny)
    }

    // MARK: - update_plan tool

    func applyUpdatePlan(_ call: ToolCall, thread: ChatThread) -> ToolResult {
        guard let todos = call.argumentDict["todos"] as? [[String: Any]] else {
            return ToolResult(success: false, llmText: "update_plan: missing todos array.",
                              summary: "Invalid plan", detail: nil, diffText: nil)
        }
        var rebuilt: [TodoItem] = []
        for entry in todos {
            let title = (entry["title"] as? String) ?? ""
            guard !title.isEmpty else { continue }
            let status = TodoStatus(rawValue: (entry["status"] as? String) ?? "pending") ?? .pending
            rebuilt.append(TodoItem(title: title, status: status, threadId: thread.id))
        }
        thread.todos = rebuilt
        thread.refreshTimeline()
        let done = rebuilt.filter { $0.status == .completed }.count
        let lines = rebuilt.map { "- [\($0.status == .completed ? "x" : " ")] \($0.title)" }.joined(separator: "\n")
        return ToolResult(success: true,
                          llmText: "Plan updated (\(done)/\(rebuilt.count) done):\n\(lines)",
                          summary: "\(done)/\(rebuilt.count) done",
                          detail: lines, diffText: nil)
    }

    // MARK: - Manual todo editing

    func addTodo(_ title: String, to thread: ChatThread) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        thread.todos.append(TodoItem(title: t, threadId: thread.id))
        persist()
    }

    func deleteTodo(_ item: TodoItem, from thread: ChatThread) {
        thread.todos.removeAll { $0.id == item.id }
        persist()
    }

    // MARK: - Schedule

    func addScheduledTask(_ task: ScheduledTask) {
        var t = task
        t.reschedule()
        scheduledTasks.append(t)
        Persistence.saveTasks(scheduledTasks)
    }

    func updateScheduledTask(_ task: ScheduledTask) {
        guard let idx = scheduledTasks.firstIndex(where: { $0.id == task.id }) else { return }
        var t = task
        t.reschedule()
        scheduledTasks[idx] = t
        Persistence.saveTasks(scheduledTasks)
    }

    func deleteScheduledTask(_ task: ScheduledTask) {
        scheduledTasks.removeAll { $0.id == task.id }
        Persistence.saveTasks(scheduledTasks)
    }

    func runScheduledTask(_ task: ScheduledTask, trigger: TaskRunTrigger = .schedule, attempt: Int = 1) {
        if trigger == .schedule, let idx = scheduledTasks.firstIndex(where: { $0.id == task.id }) {
            scheduledTasks[idx].lastRun = Date()
            scheduledTasks[idx].reschedule(from: Date())
            Persistence.saveTasks(scheduledTasks)
        }
        let thread = ChatThread(title: "⏱ \(task.name)", mode: .code, workspacePath: task.workspacePath)
        threads.insert(thread, at: 0)
        selectedThreadId = thread.id

        // Open a run-log entry and remember the usage baseline so the run reports its own delta.
        let run = TaskRun(taskID: task.id, taskName: task.name, threadID: thread.id,
                          trigger: trigger, attempt: attempt)
        thread.activeTaskRunID = run.id
        taskRunBaselines[run.id] = TaskRunBaseline(
            prompt: thread.usagePromptTokens, completion: thread.usageCompletionTokens,
            cacheHit: thread.usageCacheHitTokens, cacheMiss: thread.usageCacheMissTokens,
            startedAt: run.startedAt)
        taskRuns.append(run)
        Persistence.saveTaskRuns(taskRuns)

        sendMessage(task.prompt, in: thread)
    }

    /// Manually re-run a task now (button in the run-history UI).
    func rerunTask(_ task: ScheduledTask) {
        runScheduledTask(task, trigger: .manual)
    }

    /// Close out the in-flight TaskRun for a thread once its agent loop finishes:
    /// record status, error, token/cost delta, and which files changed. Retries on failure.
    func finalizeTaskRunIfNeeded(_ thread: ChatThread) {
        guard let runID = thread.activeTaskRunID,
              let idx = taskRuns.firstIndex(where: { $0.id == runID }) else { return }
        thread.activeTaskRunID = nil

        let baseline = taskRunBaselines.removeValue(forKey: runID)
        let since = baseline?.startedAt ?? taskRuns[idx].startedAt

        // Did the run fail? A turn that errored or was interrupted marks the run failed.
        let failedEvent = thread.events.last { $0.kind == .turnCompleted && $0.success == false }
        let interrupted = thread.events.contains { $0.kind == .turnInterrupted }
        let failed = interrupted || failedEvent != nil

        var run = taskRuns[idx]
        run.endedAt = Date()
        run.status = failed ? .failed : .success
        run.error = interrupted ? "运行被中断" : failedEvent?.summary
        run.promptTokens = thread.usagePromptTokens - (baseline?.prompt ?? 0)
        run.completionTokens = thread.usageCompletionTokens - (baseline?.completion ?? 0)
        let dHit = thread.usageCacheHitTokens - (baseline?.cacheHit ?? 0)
        let dMiss = thread.usageCacheMissTokens - (baseline?.cacheMiss ?? 0)
        run.cost = ModelPricing.forModel(selectedModel)
            .cost(cacheHit: dHit, cacheMiss: dMiss, output: run.completionTokens)
        run.changedFiles = thread.changedFilePaths(since: since)
        taskRuns[idx] = run
        Persistence.saveTaskRuns(taskRuns)

        // Failure-retry policy.
        if failed, let task = scheduledTasks.first(where: { $0.id == run.taskID }),
           task.maxRetries > 0, run.attempt <= task.maxRetries {
            let delay = Double(max(1, task.retryDelayMinutes)) * 60
            let nextAttempt = run.attempt + 1
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard let self else { return }
                if let fresh = self.scheduledTasks.first(where: { $0.id == task.id }) {
                    self.runScheduledTask(fresh, trigger: .retry, attempt: nextAttempt)
                }
            }
        }
    }

    func deleteTaskRuns(for taskID: UUID) {
        taskRuns.removeAll { $0.taskID == taskID }
        Persistence.saveTaskRuns(taskRuns)
    }

    func runs(for taskID: UUID) -> [TaskRun] {
        taskRuns.filter { $0.taskID == taskID }.sorted { $0.startedAt > $1.startedAt }
    }

    // MARK: - Plugin integration

    /// The plugin layer's gate for a tool (disabled plugin / per-tool permission level).
    func pluginGate(for kind: ToolKind) -> PluginGate {
        pluginManager.gate(for: kind)
    }

    func recordPluginRun(kind: ToolKind, success: Bool, summary: String, durationMs: Int?, threadID: UUID?) {
        pluginManager.record(kind: kind, success: success, summary: summary,
                             durationMs: durationMs, threadID: threadID)
    }

    /// Record the outcome of a finished tool call: a change-review entry for write/edit,
    /// and a plugin run-log entry for every tool.
    func recordToolOutcome(call: ToolCall, result: ToolResult, thread: ChatThread, turnID: UUID) {
        if let kind = call.kind {
            recordPluginRun(kind: kind, success: result.success, summary: result.summary,
                            durationMs: result.durationMs, threadID: thread.id)
        }
        guard result.success, let kind = call.kind, kind == .writeFile || kind == .editFile,
              let abs = result.resolvedPath, let changeKind = result.changeKind else { return }
        let rel = Self.relativePath(abs, workspace: thread.workspacePath)
        let turnIndex = thread.turns.first(where: { $0.id == turnID })?.index ?? thread.turns.count
        let change = FileChange(
            path: rel, absolutePath: abs, turnID: turnID, turnIndex: turnIndex,
            kind: changeKind, oldContent: result.oldContent, newContent: result.newContent,
            diffText: result.diffText ?? "", additions: result.additions ?? 0,
            deletions: result.deletions ?? 0)
        thread.recordFileChange(change)
    }

    // MARK: - Change review

    /// Revert a single recorded change: restore the prior content, or delete a file the
    /// agent created. Marks the change reverted so the panel reflects it.
    func revertFileChange(_ change: FileChange, in thread: ChatThread) {
        guard let idx = thread.fileChanges.firstIndex(where: { $0.id == change.id }) else { return }
        do {
            if change.kind == .created, change.oldContent == nil {
                if FileManager.default.fileExists(atPath: change.absolutePath) {
                    try FileManager.default.removeItem(atPath: change.absolutePath)
                }
            } else {
                try (change.oldContent ?? "").write(toFile: change.absolutePath, atomically: true, encoding: .utf8)
            }
            thread.fileChanges[idx].status = .reverted
            persist()
        } catch {
            NSSound.beep()
        }
    }

    func acceptFileChange(_ change: FileChange, in thread: ChatThread) {
        guard let idx = thread.fileChanges.firstIndex(where: { $0.id == change.id }) else { return }
        thread.fileChanges[idx].status = .accepted
        persist()
    }

    /// Revert every non-reverted change to a file back to the content before the agent
    /// first touched it (or delete a file the agent created).
    func revertFile(absolutePath: String, in thread: ChatThread) {
        let group = thread.fileChanges.filter { $0.absolutePath == absolutePath && $0.status != .reverted }
        guard let earliest = group.min(by: { $0.timestamp < $1.timestamp }) else { return }
        do {
            if earliest.kind == .created, earliest.oldContent == nil {
                if FileManager.default.fileExists(atPath: absolutePath) {
                    try FileManager.default.removeItem(atPath: absolutePath)
                }
            } else {
                try (earliest.oldContent ?? "").write(toFile: absolutePath, atomically: true, encoding: .utf8)
            }
            for i in thread.fileChanges.indices
            where thread.fileChanges[i].absolutePath == absolutePath && thread.fileChanges[i].status != .reverted {
                thread.fileChanges[i].status = .reverted
            }
            persist()
        } catch {
            NSSound.beep()
        }
    }

    func acceptFile(absolutePath: String, in thread: ChatThread) {
        for i in thread.fileChanges.indices
        where thread.fileChanges[i].absolutePath == absolutePath && thread.fileChanges[i].status == .pending {
            thread.fileChanges[i].status = .accepted
        }
        persist()
    }

    func acceptAllChanges(in thread: ChatThread, turnID: UUID? = nil) {
        for i in thread.fileChanges.indices where thread.fileChanges[i].status == .pending {
            if turnID == nil || thread.fileChanges[i].turnID == turnID {
                thread.fileChanges[i].status = .accepted
            }
        }
        persist()
    }

    func revealInFinder(_ absolutePath: String) {
        let url = URL(fileURLWithPath: absolutePath)
        if FileManager.default.fileExists(atPath: absolutePath) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url.deletingLastPathComponent()])
        }
    }

    func openFile(_ absolutePath: String) {
        guard FileManager.default.fileExists(atPath: absolutePath) else {
            revealInFinder(absolutePath); return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: absolutePath))
    }

    /// Open a workspace-relative (or absolute) path produced by a tool result.
    func openWorkspaceRelative(_ path: String, workspace: String?) {
        let abs: String
        if path.hasPrefix("/") {
            abs = path
        } else if let workspace, !workspace.isEmpty {
            abs = (workspace as NSString).appendingPathComponent(path)
        } else {
            abs = path
        }
        openFile(abs)
    }

    static func relativePath(_ absolute: String, workspace: String?) -> String {
        guard let workspace, !workspace.isEmpty else { return (absolute as NSString).lastPathComponent }
        let base = workspace.hasSuffix("/") ? workspace : workspace + "/"
        if absolute.hasPrefix(base) { return String(absolute.dropFirst(base.count)) }
        return (absolute as NSString).lastPathComponent
    }

    // MARK: - Persistence

    func persist() {
        Persistence.saveThreads(threads)
    }
}
