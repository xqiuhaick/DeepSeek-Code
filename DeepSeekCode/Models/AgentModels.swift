import Foundation
import Observation

// MARK: - Permission & approval

/// How much filesystem / shell access the agent is granted.
/// Mirrors the Kun runtime's read-only / workspace-write / full-access modes.
enum PermissionMode: String, CaseIterable, Identifiable, Codable {
    case readOnly       = "Read only"
    case workspaceWrite = "Workspace write"
    case fullAccess     = "Full access"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .readOnly:       return "只读"
        case .workspaceWrite: return "工作区可写"
        case .fullAccess:     return "完全访问"
        }
    }

    var detail: String {
        switch self {
        case .readOnly:       return "可读取文件、执行搜索，但不能修改任何内容或运行命令。"
        case .workspaceWrite: return "可在工作区内读取、编辑、创建文件并运行命令。"
        case .fullAccess:     return "无路径限制，可操作任意文件并运行任意命令。"
        }
    }

    var sfSymbol: String {
        switch self {
        case .readOnly:       return "eye"
        case .workspaceWrite: return "pencil.and.outline"
        case .fullAccess:     return "lock.open"
        }
    }
}

/// When to pause and ask the user before a tool runs.
enum ApprovalPolicy: String, CaseIterable, Identifiable, Codable {
    case autoApprove  = "Auto-approve"
    case approveEdits = "Approve edits & commands"
    case approveAll   = "Approve everything"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .autoApprove:  return "自动批准"
        case .approveEdits: return "编辑/命令需批准"
        case .approveAll:   return "全部需批准"
        }
    }

    var detail: String {
        switch self {
        case .autoApprove:  return "自动执行所有工具，最快但最不安全。"
        case .approveEdits: return "读取自动执行；写入与命令需要你批准。"
        case .approveAll:   return "每次工具调用都需要你批准。"
        }
    }
}

/// Composer-facing access preset (Codex-style): bundles permission + approval.
enum AccessPreset: String, CaseIterable, Identifiable {
    case requestApproval
    case smartApproval
    case fullAccess

    var id: String { rawValue }

    var label: String {
        switch self {
        case .requestApproval: return "请求批准"
        case .smartApproval:   return "替我审批"
        case .fullAccess:      return "完全访问"
        }
    }

    var detail: String {
        switch self {
        case .requestApproval: return "编辑外部文件和使用互联网时始终询问"
        case .smartApproval:   return "仅对检测到的风险操作请求批准"
        case .fullAccess:      return "可不受限制地访问互联网和您电脑上的任何文件"
        }
    }

    var sfSymbol: String {
        switch self {
        case .requestApproval: return "hand.raised"
        case .smartApproval:   return "checkmark.shield"
        case .fullAccess:      return "exclamationmark.circle"
        }
    }

    var permissionMode: PermissionMode {
        switch self {
        case .requestApproval, .smartApproval: return .workspaceWrite
        case .fullAccess:                      return .fullAccess
        }
    }

    var approvalPolicy: ApprovalPolicy {
        switch self {
        case .requestApproval: return .approveAll
        case .smartApproval:   return .approveEdits
        case .fullAccess:      return .autoApprove
        }
    }

    static func matching(permission: PermissionMode, approval: ApprovalPolicy) -> AccessPreset {
        switch (permission, approval) {
        case (.fullAccess, .autoApprove): return .fullAccess
        case (_, .approveAll):            return .requestApproval
        case (.readOnly, _):             return .requestApproval
        default:                          return .smartApproval
        }
    }

    @MainActor
    func apply(to settings: AgentSettings) {
        settings.permissionMode = permissionMode
        settings.approvalPolicy = approvalPolicy
    }
}

/// Reasoning effort for the thinking (reasoner) model, surfaced next to the
/// send button. Mapped to the OpenAI-compatible `reasoning_effort` field.
enum ReasoningEffort: String, CaseIterable, Identifiable, Codable {
    case low, medium, high
    case ultraHigh = "xhigh"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .low:       return "低"
        case .medium:    return "中"
        case .high:      return "高"
        case .ultraHigh: return "超高"
        }
    }
}

/// Persisted agent configuration.
@Observable
@MainActor
final class AgentSettings {
    var permissionMode: PermissionMode {
        didSet { UserDefaults.standard.set(permissionMode.rawValue, forKey: "ds_permissionMode") }
    }
    var approvalPolicy: ApprovalPolicy {
        didSet { UserDefaults.standard.set(approvalPolicy.rawValue, forKey: "ds_approvalPolicy") }
    }
    var maxSteps: Int {
        didSet { UserDefaults.standard.set(maxSteps, forKey: "ds_maxSteps") }
    }
    var temperature: Double {
        didSet { UserDefaults.standard.set(temperature, forKey: "ds_temperature") }
    }
    var maxTokens: Int {
        didSet { UserDefaults.standard.set(maxTokens, forKey: "ds_maxTokens") }
    }
    var baseURL: String {
        didSet { UserDefaults.standard.set(baseURL, forKey: "ds_baseURL") }
    }
    var reasoningEffort: ReasoningEffort {
        didSet { UserDefaults.standard.set(reasoningEffort.rawValue, forKey: "ds_reasoningEffort") }
    }
    /// Whether the reasoner model's thinking trace is shown in the chat. Default off (hidden).
    var showReasoning: Bool {
        didSet { UserDefaults.standard.set(showReasoning, forKey: "ds_showReasoning") }
    }
    /// When enabled, long conversations are summarized automatically between turns.
    var compactionEnabled: Bool {
        didSet { UserDefaults.standard.set(compactionEnabled, forKey: "ds_compactionEnabled") }
    }
    /// Model context window in tokens, used as the denominator for the compaction trigger.
    var compactionContextTokens: Int {
        didSet { UserDefaults.standard.set(compactionContextTokens, forKey: "ds_compactionContextTokens") }
    }
    /// Fraction of the context window at which a conversation is compacted (0...1).
    /// Kept high so compaction (which busts the prompt-cache prefix) runs as rarely as possible.
    var compactionThresholdRatio: Double {
        didSet { UserDefaults.standard.set(compactionThresholdRatio, forKey: "ds_compactionThresholdRatio") }
    }
    /// Number of most recent messages kept verbatim after compaction (the rest is summarized).
    /// Small so the runway to the next compaction is long; the boundary is snapped to a turn start.
    var compactionKeepRecentMessages: Int {
        didSet { UserDefaults.standard.set(compactionKeepRecentMessages, forKey: "ds_compactionKeepRecentMessages") }
    }
    /// Wall-clock limit for a single run_command, in seconds. 0 disables the limit.
    /// A timed-out command is terminated so a hung process can't stall the turn.
    var commandTimeout: TimeInterval {
        didSet { UserDefaults.standard.set(commandTimeout, forKey: "ds_commandTimeout") }
    }
    /// Expose OpenClaw computer-use (`computer_use` tool) to the agent.
    var computerUseEnabled: Bool {
        didSet { UserDefaults.standard.set(computerUseEnabled, forKey: "ds_computerUseEnabled") }
    }
    /// OpenClaw agent id passed to `openclaw agent --agent`.
    var openclawAgentID: String {
        didSet { UserDefaults.standard.set(openclawAgentID, forKey: "ds_openclawAgentID") }
    }
    /// Wall-clock limit for a single computer_use turn, in seconds.
    var computerUseTimeout: TimeInterval {
        didSet { UserDefaults.standard.set(computerUseTimeout, forKey: "ds_computerUseTimeout") }
    }
    var webToolsEnabled: Bool {
        didSet { UserDefaults.standard.set(webToolsEnabled, forKey: "ds_webToolsEnabled") }
    }
    var mcpEnabled: Bool {
        didSet { UserDefaults.standard.set(mcpEnabled, forKey: "ds_mcpEnabled") }
    }
    var skillsEnabled: Bool {
        didSet { UserDefaults.standard.set(skillsEnabled, forKey: "ds_skillsEnabled") }
    }
    var skillExtraRoots: [String] {
        didSet { UserDefaults.standard.set(skillExtraRoots, forKey: "ds_skillExtraRoots") }
    }
    var tokenEconomyEnabled: Bool {
        didSet { UserDefaults.standard.set(tokenEconomyEnabled, forKey: "ds_tokenEconomyEnabled") }
    }
    var backgroundScheduleEnabled: Bool {
        didSet { UserDefaults.standard.set(backgroundScheduleEnabled, forKey: "ds_backgroundSchedule") }
    }

    init() {
        let d = UserDefaults.standard
        permissionMode = PermissionMode(rawValue: d.string(forKey: "ds_permissionMode") ?? "") ?? .workspaceWrite
        approvalPolicy = ApprovalPolicy(rawValue: d.string(forKey: "ds_approvalPolicy") ?? "") ?? .approveEdits
        maxSteps = d.object(forKey: "ds_maxSteps") as? Int ?? 24
        temperature = d.object(forKey: "ds_temperature") as? Double ?? 0.3
        maxTokens = d.object(forKey: "ds_maxTokens") as? Int ?? 4096
        baseURL = d.string(forKey: "ds_baseURL") ?? "https://api.deepseek.com"
        reasoningEffort = ReasoningEffort(rawValue: d.string(forKey: "ds_reasoningEffort") ?? "") ?? .medium
        showReasoning = d.object(forKey: "ds_showReasoning") as? Bool ?? false
        compactionEnabled = d.object(forKey: "ds_compactionEnabled") as? Bool ?? true
        compactionContextTokens = d.object(forKey: "ds_compactionContextTokens") as? Int ?? 65_536
        compactionThresholdRatio = d.object(forKey: "ds_compactionThresholdRatio") as? Double ?? 0.7
        compactionKeepRecentMessages = d.object(forKey: "ds_compactionKeepRecentMessages") as? Int ?? 6
        commandTimeout = d.object(forKey: "ds_commandTimeout") as? Double ?? 120
        computerUseEnabled = d.object(forKey: "ds_computerUseEnabled") as? Bool ?? true
        openclawAgentID = d.string(forKey: "ds_openclawAgentID") ?? "main"
        computerUseTimeout = d.object(forKey: "ds_computerUseTimeout") as? Double ?? 300
        webToolsEnabled = d.object(forKey: "ds_webToolsEnabled") as? Bool ?? true
        mcpEnabled = d.object(forKey: "ds_mcpEnabled") as? Bool ?? true
        skillsEnabled = d.object(forKey: "ds_skillsEnabled") as? Bool ?? true
        skillExtraRoots = d.stringArray(forKey: "ds_skillExtraRoots") ?? []
        tokenEconomyEnabled = d.object(forKey: "ds_tokenEconomyEnabled") as? Bool ?? true
        backgroundScheduleEnabled = d.object(forKey: "ds_backgroundSchedule") as? Bool ?? false
    }
}

// MARK: - Composer attachments

/// An attachment staged in the composer before sending.
enum ComposerAttachment: Identifiable, Equatable {
    case file(path: String)
    case image(id: UUID, data: Data, name: String)

    var id: String {
        switch self {
        case .file(let path):       return "f:" + path
        case .image(let id, _, _):  return "i:" + id.uuidString
    }
    }

    var displayName: String {
        switch self {
        case .file(let path):       return (path as NSString).lastPathComponent
        case .image(_, _, let name): return name
        }
    }
}

// MARK: - Tool kinds

/// The native local tools the agent can call. Each maps to a DeepSeek function.
enum ToolKind: String, CaseIterable, Codable {
    case readFile    = "read_file"
    case writeFile   = "write_file"
    case editFile    = "edit_file"
    case listDir     = "list_dir"
    case runCommand  = "run_command"
    case grep        = "grep"
    case updatePlan  = "update_plan"
    case computerUse = "computer_use"
    case webFetch    = "web_fetch"
    case webSearch   = "web_search"

    var sfSymbol: String {
        switch self {
        case .readFile:    return "doc.text"
        case .writeFile:   return "square.and.pencil"
        case .editFile:    return "pencil.line"
        case .listDir:     return "folder"
        case .runCommand:  return "terminal"
        case .grep:        return "magnifyingglass"
        case .updatePlan:  return "checklist"
        case .computerUse: return "display"
        case .webFetch:    return "globe"
        case .webSearch:   return "magnifyingglass.circle"
        }
    }

    /// Whether this tool mutates state (file writes / shell). Used for permission checks.
    var isMutating: Bool {
        switch self {
        case .writeFile, .editFile, .runCommand, .computerUse: return true
        case .readFile, .listDir, .grep, .updatePlan, .webFetch, .webSearch: return false
        }
    }
}

// MARK: - Tool call (model → app)

/// A single tool invocation requested by the model.
struct ToolCall: Identifiable, Codable, Sendable, Hashable {
    let id: String          // provider tool_call_id
    let name: String        // ToolKind raw value
    let arguments: String   // raw JSON string

    var kind: ToolKind? { ToolKind(rawValue: name) }

    /// Parsed argument dictionary (best-effort).
    var argumentDict: [String: Any] {
        guard let data = arguments.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return obj
    }

    func string(_ key: String) -> String? { argumentDict[key] as? String }
}

// MARK: - Tool execution result

struct DiffLine: Identifiable {
    enum Kind { case context, add, remove }
    let id = UUID()
    let kind: Kind
    let text: String
}

// MARK: - Shared tool value types

/// How a file was changed by a write / edit tool. Drives the change-review panel.
enum FileChangeKind: String, Codable, Sendable, Hashable {
    case created, modified, deleted

    var label: String {
        switch self {
        case .created:  return "新增"
        case .modified: return "修改"
        case .deleted:  return "删除"
        }
    }

    var sfSymbol: String {
        switch self {
        case .created:  return "plus.circle"
        case .modified: return "pencil.circle"
        case .deleted:  return "minus.circle"
        }
    }
}

/// One structured grep hit: relative path, 1-based line number, and the line text.
struct GrepMatch: Codable, Sendable, Hashable, Identifiable {
    var id: String { "\(path):\(line)" }
    let path: String
    let line: Int
    let text: String
}

/// The outcome of running a tool locally.
/// Also conforms to `Error` so it can be used as a `Result` failure during path resolution.
struct ToolResult: Sendable, Error {
    var success: Bool
    /// Text fed back to the model.
    var llmText: String
    /// Short one-line summary for the collapsed card header.
    var summary: String
    /// Optional rich body shown when the card is expanded.
    var detail: String?
    /// Optional unified-diff text for edit/write tools.
    var diffText: String?

    // MARK: Enriched metadata (all optional; default nil so existing call sites compile)

    /// Absolute path the tool acted on (read / write / edit / list). Used for "open file".
    var resolvedPath: String?
    /// For write / edit: whether the file was created, modified, or deleted.
    var changeKind: FileChangeKind?
    /// For write / edit: file content before the change (enables undo + pre-execution preview).
    var oldContent: String?
    /// For write / edit: file content after the change.
    var newContent: String?
    /// Added / removed line counts derived from the diff.
    var additions: Int?
    var deletions: Int?
    /// For run_command: process exit code and wall-clock duration.
    var exitCode: Int32?
    var durationMs: Int?
    /// For grep: structured matches for a clickable result list.
    var grepMatches: [GrepMatch]?
}

// MARK: - Tool invocation (UI state)

enum ToolStatus: String, Codable, Equatable, Hashable {
    case pending
    case awaitingApproval
    case running
    case success
    case failed
    case denied
}

/// Observable UI state for one tool call in the timeline.
@Observable
@MainActor
final class ToolInvocation: Identifiable {
    nonisolated let id: UUID
    let call: ToolCall
    var status: ToolStatus
    var result: ToolResult?
    var expanded: Bool
    /// Live stdout/stderr streamed from run_command while it executes.
    var liveOutput: String = ""

    init(call: ToolCall) {
        self.id = UUID()
        self.call = call
        self.status = .pending
        self.expanded = false
    }

    var kind: ToolKind? { call.kind }

    /// Human title for the card header, e.g. "Read  Sources/App.swift".
    var title: String {
        switch kind {
        case .readFile:   return call.string("path") ?? "Read file"
        case .writeFile:  return call.string("path") ?? "Write file"
        case .editFile:   return call.string("path") ?? "Edit file"
        case .listDir:    return call.string("path") ?? "."
        case .runCommand: return call.string("command") ?? "Run command"
        case .grep:        return call.string("pattern") ?? "Search"
        case .updatePlan:  return "Update plan"
        case .computerUse: return call.string("task").map { String($0.prefix(80)) } ?? "Computer use"
        case .webFetch:    return call.string("url") ?? "Fetch URL"
        case .webSearch:   return call.string("query") ?? "Web search"
        case nil:          return call.name
        }
    }

    var verb: String {
        switch kind {
        case .readFile:    return "读取"
        case .writeFile:   return "写入"
        case .editFile:    return "编辑"
        case .listDir:     return "列目录"
        case .runCommand:  return "运行"
        case .grep:        return "搜索"
        case .updatePlan:  return "更新计划"
        case .computerUse: return "操控电脑"
        case .webFetch:    return "抓取网页"
        case .webSearch:   return "网络搜索"
        case nil:          return "工具"
        }
    }

    func apply(_ result: ToolResult) {
        self.result = result
        self.status = result.success ? .success : .failed
    }
}
