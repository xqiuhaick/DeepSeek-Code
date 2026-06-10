import Foundation

enum ToolPolicy: String, Codable, CaseIterable {
    case auto
    case onRequest
    case suggest
    case never

    var label: String {
        switch self {
        case .auto: return "自动"
        case .onRequest: return "请求时"
        case .suggest: return "建议"
        case .never: return "禁用"
        }
    }

    var requiresApproval: Bool {
        switch self {
        case .auto, .suggest: return false
        case .onRequest: return true
        case .never: return true
        }
    }
}

struct ToolExecutionContext: Sendable {
    var turnID: UUID
    var threadID: UUID
    var workspacePath: String?
    var permission: PermissionMode
    var readTracker: ReadTracker?
    /// Wall-clock limit for a single run_command, in seconds. 0 disables the limit.
    var commandTimeout: TimeInterval = 120
    /// Wall-clock limit for a single computer_use turn, in seconds.
    var computerUseTimeout: TimeInterval = 300
    /// OpenClaw agent id for computer_use delegation.
    var openclawAgentID: String = "main"
}

enum ToolExecutionUpdate: Sendable {
    case started(ToolCall)
    case outputDelta(String)
    case completed(ToolResult)
}

@MainActor
protocol ToolHost {
    func policy(for call: ToolCall, settings: AgentSettings, sessionAutoApprove: Set<ToolKind>) -> ToolPolicy
    func execute(_ call: ToolCall, context: ToolExecutionContext) async -> ToolResult
    func stream(_ call: ToolCall, context: ToolExecutionContext) -> AsyncStream<ToolExecutionUpdate>
}

@MainActor
final class LocalToolHost: ToolHost {
    func policy(for call: ToolCall, settings: AgentSettings, sessionAutoApprove: Set<ToolKind>) -> ToolPolicy {
        if ExtendedToolExecutor.handles(call.name) { return .auto }
        guard let kind = call.kind else { return .never }

        // run_command follows command-risk classification (see CommandSafety),
        // not the blanket "is mutating" rule.
        if kind == .runCommand {
            let risk = CommandSafety.classify(call.string("command"))
            if risk == .dangerous { return .onRequest }   // always ask
            if sessionAutoApprove.contains(kind) { return .auto }
            switch settings.approvalPolicy {
            case .autoApprove:  return .auto
            case .approveEdits: return risk == .safe ? .auto : .onRequest
            case .approveAll:   return .onRequest
            }
        }

        if kind == .computerUse { return .onRequest }

        if sessionAutoApprove.contains(kind) { return .auto }
        switch settings.approvalPolicy {
        case .autoApprove:
            return .auto
        case .approveEdits:
            return kind.isMutating ? .onRequest : .auto
        case .approveAll:
            return .onRequest
        }
    }

    func execute(_ call: ToolCall, context: ToolExecutionContext) async -> ToolResult {
        guard let kind = call.kind else {
            return ToolResult(success: false, llmText: "Unknown tool: \(call.name)",
                              summary: "Unknown tool", detail: nil, diffText: nil)
        }

        if let blocked = readBeforeEditGuard(for: call, context: context) {
            return blocked
        }

        let result = await ToolExecutor.execute(
            call,
            workspace: context.workspacePath,
            permission: context.permission,
            commandTimeout: context.commandTimeout,
            threadID: context.threadID,
            computerUseTimeout: context.computerUseTimeout,
            openclawAgentID: context.openclawAgentID
        )
        recordReadHints(for: kind, call: call, context: context, result: result)
        return result
    }

    func stream(_ call: ToolCall, context: ToolExecutionContext) -> AsyncStream<ToolExecutionUpdate> {
        AsyncStream { continuation in
            // Emit `.started` synchronously so it always precedes any output that
            // the work task below produces.
            continuation.yield(.started(call))

            guard call.kind == .runCommand else {
                Task { @MainActor in
                    let result = await execute(call, context: context)
                    continuation.yield(.completed(result))
                    continuation.finish()
                }
                return
            }

            Task {
                for await event in ToolExecutor.runCommandStream(
                    call,
                    workspace: context.workspacePath,
                    permission: context.permission,
                    timeout: context.commandTimeout
                ) {
                    switch event {
                    case .chunk(let text):
                        continuation.yield(.outputDelta(text))
                    case .done(let result):
                        continuation.yield(.completed(result))
                    }
                }
                continuation.finish()
            }
        }
    }

    private func readBeforeEditGuard(for call: ToolCall, context: ToolExecutionContext) -> ToolResult? {
        // Only surgical edits require a prior read. write_file is allowed to create
        // brand-new files, so it must not be gated on read-before-edit.
        guard let kind = call.kind, kind == .editFile else { return nil }
        guard let path = call.string("path"), !path.isEmpty else { return nil }
        if context.readTracker?.hasRead(path) == true {
            return nil
        }
        return ToolResult(
            success: false,
            llmText: "Blocked: read the target file before editing it in the same turn.",
            summary: "Read-before-edit required",
            detail: nil,
            diffText: nil
        )
    }

    private func recordReadHints(for kind: ToolKind, call: ToolCall, context: ToolExecutionContext, result: ToolResult) {
        guard let tracker = context.readTracker else { return }
        switch kind {
        case .readFile:
            tracker.recordRead(call.string("path"))
        case .listDir:
            tracker.recordRead(call.string("path"))
        case .grep:
            if let scope = call.string("path") {
                tracker.recordRead(scope)
            } else if let pattern = call.string("pattern"), !pattern.isEmpty {
                tracker.recordRead(".")
            }
        case .writeFile, .editFile, .runCommand, .computerUse, .updatePlan, .webFetch, .webSearch:
            break
        }

        if kind.isMutating, let path = call.string("path"), result.success {
            tracker.recordRead(path)
        }
    }
}
