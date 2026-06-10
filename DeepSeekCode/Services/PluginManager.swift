import Foundation
import Observation

// MARK: - Plugin manager
// Owns the plugin registry and per-plugin run log. The native tools are exposed as a
// non-removable built-in "core" plugin, so plugin enable/disable and per-tool
// permission levels become a real gate on tool execution.

/// The decision the plugin layer contributes for a given tool call.
enum PluginGate {
    case allow             // plugin layer imposes nothing extra
    case requireApproval   // tool permission is "onRequest"
    case blocked(String)   // plugin disabled, or tool permission is "never"
}

@Observable
@MainActor
final class PluginManager {

    /// Stable id for the built-in plugin so it survives reloads and never duplicates.
    static let builtinID = UUID(uuidString: "00000000-0000-0000-0000-00000000C0DE")!

    var plugins: [Plugin] = []
    /// Newest-last run log, capped to keep persistence small.
    var runLog: [PluginRunLogEntry] = []

    private let logCap = 500

    init() {
        plugins = Persistence.loadPlugins()
        runLog = Persistence.loadPluginRunLog()
        ensureBuiltin()
    }

    // MARK: Built-in plugin

    private static func builtinTools() -> [PluginTool] {
        ToolKind.allCases.map { kind in
            PluginTool(
                name: kind.rawValue,
                detail: Self.detail(for: kind),
                mutating: kind.isMutating,
                permission: .auto,
                toolKindRaw: kind.rawValue)
        }
    }

    private static func detail(for kind: ToolKind) -> String {
        switch kind {
        case .readFile:   return "读取工作区中的文本文件（带行号）。"
        case .writeFile:  return "新建文件或覆盖现有文件的全部内容。"
        case .editFile:   return "对文件中唯一匹配的片段做精确替换。"
        case .listDir:    return "列出某个目录下的文件与子目录。"
        case .runCommand: return "在工作区目录中执行 shell 命令。"
        case .grep:        return "用正则在工作区中搜索匹配行。"
        case .updatePlan:  return "更新本次对话的待办清单。"
        case .computerUse: return "通过 OpenClaw 操控电脑（浏览器、桌面、系统搜索等）。"
        case .webFetch:    return "抓取网页 URL 内容。"
        case .webSearch:   return "搜索互联网并返回结果列表。"
        }
    }

    /// Make sure the built-in plugin exists and its tool list matches the current ToolKind set,
    /// preserving any permission levels the user has already chosen.
    func ensureBuiltin() {
        let freshTools = Self.builtinTools()
        if let idx = plugins.firstIndex(where: { $0.id == Self.builtinID }) {
            var existing = plugins[idx]
            let chosen = Dictionary(uniqueKeysWithValues: existing.tools.map { ($0.name, $0.permission) })
            existing.tools = freshTools.map { tool in
                var t = tool
                if let p = chosen[tool.name] { t.permission = p }
                return t
            }
            existing.builtin = true
            existing.name = "内置工具"
            plugins[idx] = existing
        } else {
            let core = Plugin(
                id: Self.builtinID,
                name: "内置工具",
                summary: "DeepSeek Code 的原生文件、搜索与命令工具。",
                version: "1.0",
                enabled: true,
                builtin: true,
                iconSystemName: "shippingbox",
                tools: freshTools,
                config: [])
            plugins.insert(core, at: 0)
        }
        Persistence.savePlugins(plugins)
    }

    // MARK: Lookups used by the agent loop

    func tool(for kind: ToolKind) -> (plugin: Plugin, tool: PluginTool)? {
        for plugin in plugins {
            if let t = plugin.tools.first(where: { $0.toolKind == kind }) {
                return (plugin, t)
            }
        }
        return nil
    }

    /// The plugin layer's contribution to whether/how a tool may run.
    func gate(for kind: ToolKind) -> PluginGate {
        guard let (plugin, tool) = tool(for: kind) else { return .allow }
        if !plugin.enabled { return .blocked("插件「\(plugin.name)」已禁用") }
        switch tool.permission {
        case .never:     return .blocked("工具「\(tool.name)」在插件中被设为禁用")
        case .onRequest: return .requireApproval
        case .auto, .suggest: return .allow
        }
    }

    // MARK: Run log

    func record(kind: ToolKind, success: Bool, summary: String, durationMs: Int?, threadID: UUID?) {
        guard let (plugin, tool) = tool(for: kind) else { return }
        let entry = PluginRunLogEntry(
            pluginID: plugin.id,
            pluginName: plugin.name,
            toolName: tool.name,
            success: success,
            summary: summary,
            durationMs: durationMs,
            threadID: threadID)
        runLog.append(entry)
        if runLog.count > logCap { runLog.removeFirst(runLog.count - logCap) }
        Persistence.savePluginRunLog(runLog)
    }

    func log(for pluginID: UUID) -> [PluginRunLogEntry] {
        runLog.filter { $0.pluginID == pluginID }.sorted { $0.timestamp > $1.timestamp }
    }

    func clearLog(for pluginID: UUID) {
        runLog.removeAll { $0.pluginID == pluginID }
        Persistence.savePluginRunLog(runLog)
    }

    // MARK: Mutations

    func setEnabled(_ enabled: Bool, pluginID: UUID) {
        guard let idx = plugins.firstIndex(where: { $0.id == pluginID }) else { return }
        plugins[idx].enabled = enabled
        Persistence.savePlugins(plugins)
    }

    func setPermission(_ policy: ToolPolicy, toolName: String, pluginID: UUID) {
        guard let pIdx = plugins.firstIndex(where: { $0.id == pluginID }),
              let tIdx = plugins[pIdx].tools.firstIndex(where: { $0.name == toolName }) else { return }
        plugins[pIdx].tools[tIdx].permission = policy
        Persistence.savePlugins(plugins)
    }

    func updateConfig(_ value: String, key: String, pluginID: UUID) {
        guard let pIdx = plugins.firstIndex(where: { $0.id == pluginID }),
              let fIdx = plugins[pIdx].config.firstIndex(where: { $0.key == key }) else { return }
        plugins[pIdx].config[fIdx].value = value
        Persistence.savePlugins(plugins)
    }

    func addPlugin(_ plugin: Plugin) {
        plugins.append(plugin)
        Persistence.savePlugins(plugins)
    }

    func removePlugin(_ id: UUID) {
        guard let plugin = plugins.first(where: { $0.id == id }), !plugin.builtin else { return }
        plugins.removeAll { $0.id == id }
        clearLog(for: id)
        Persistence.savePlugins(plugins)
    }
}
