import Foundation

enum ExtendedToolExecutor {
    static func handles(_ name: String) -> Bool {
        name.hasPrefix("mcp_") || name.hasPrefix("skill_")
            || name == "mcp_search" || name == "mcp_describe" || name == "mcp_call" || name == "mcp_refresh_catalog"
            || name == "schedule_list" || name == "schedule_create"
            || name == "memory_read" || name == "memory_write" || name == "memory_list"
            || name == "delegate_task"
    }

    @MainActor
    static func execute(_ call: ToolCall, appState: AppState, thread: ChatThread) async -> ToolResult {
        switch call.name {
        case "mcp_search":
            return await MCPProgressiveTools.search(query: call.string("query") ?? "")
        case "mcp_describe":
            return await MCPProgressiveTools.describe(server: call.string("server") ?? "", tool: call.string("tool") ?? "")
        case "mcp_call":
            var args = call.argumentDict["arguments"] as? [String: Any] ?? call.argumentDict
            args.removeValue(forKey: "server")
            args.removeValue(forKey: "tool")
            return await MCPProgressiveTools.call(
                server: call.string("server") ?? "",
                tool: call.string("tool") ?? "",
                arguments: args,
                workspace: thread.workspacePath
            )
        case "mcp_refresh_catalog":
            return await MCPProgressiveTools.refreshCatalog()
        case "schedule_list":
            return ScheduleAgentTools.list(appState: appState)
        case "schedule_create":
            return ScheduleAgentTools.create(
                name: call.string("name") ?? "Task",
                prompt: call.string("prompt") ?? "",
                recurrence: call.string("recurrence") ?? "daily",
                appState: appState
            )
        case "memory_read":
            let key = call.string("key") ?? ""
            let val = SessionMemoryService.read(key: key) ?? "(empty)"
            return ToolResult(success: true, llmText: val, summary: "Memory read", detail: nil, diffText: nil)
        case "memory_write":
            let key = call.string("key") ?? ""
            let value = call.string("value") ?? ""
            SessionMemoryService.write(key: key, value: value)
            return ToolResult(success: true, llmText: "Stored.", summary: "Memory write", detail: nil, diffText: nil)
        case "memory_list":
            let all = SessionMemoryService.list()
            let text = all.isEmpty ? "(empty)" : all.map { "\($0.key): \($0.value.prefix(80))" }.joined(separator: "\n")
            return ToolResult(success: true, llmText: text, summary: "Memory list", detail: nil, diffText: nil)
        case "delegate_task":
            let task = call.string("task") ?? ""
            return ToolResult(
                success: true,
                llmText: "[Subagent delegated — continue in main thread]\nTask: \(task)\nComplete this as the next focused step.",
                summary: "Delegate", detail: nil, diffText: nil
            )
        default:
            if call.name.hasPrefix("skill_") {
                return SkillToolRegistry.execute(
                    name: call.name, task: call.string("task") ?? "",
                    workspacePath: thread.workspacePath,
                    extraRoots: appState.agentSettings.skillExtraRoots
                )
            }
            if call.name.hasPrefix("mcp_") {
                return await ToolExecutor.executeMCP(call, workspace: thread.workspacePath)
            }
            return ToolResult(success: false, llmText: "Unknown extended tool: \(call.name)",
                              summary: "未知工具", detail: nil, diffText: nil)
        }
    }
}
