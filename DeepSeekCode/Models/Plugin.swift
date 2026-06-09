import Foundation

// MARK: - Plugin system (MVP)
// A plugin is a named bundle of tools the agent can call. The built-in native tools
// (read_file, write_file, …) are presented as a non-removable "core" plugin so the
// plugin surface is consistent and per-tool permission levels are enforceable.

/// One tool a plugin exposes, plus the permission level the user has assigned it.
/// `ToolPolicy` is reused from the tool host (auto / onRequest / suggest / never).
struct PluginTool: Codable, Hashable, Identifiable {
    var id: String { name }
    var name: String
    var detail: String
    var mutating: Bool
    var permission: ToolPolicy

    /// The native ToolKind this maps to, if any (built-in plugin only).
    var toolKindRaw: String?
    var toolKind: ToolKind? { toolKindRaw.flatMap(ToolKind.init(rawValue:)) }
}

/// An editable configuration field shown on the plugin's config page.
struct PluginConfigField: Codable, Hashable, Identifiable {
    var id: String { key }
    var key: String
    var label: String
    var value: String
    var placeholder: String = ""
    var secret: Bool = false
}

struct Plugin: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var summary: String
    var version: String = "1.0"
    var enabled: Bool = true
    /// Built-in plugins cannot be deleted and are always present.
    var builtin: Bool = false
    var iconSystemName: String = "puzzlepiece.extension"
    var tools: [PluginTool] = []
    var config: [PluginConfigField] = []

    var mutatingToolCount: Int { tools.filter { $0.mutating }.count }
}

/// One recorded plugin tool invocation, for the per-plugin run log.
struct PluginRunLogEntry: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var pluginID: UUID
    var pluginName: String
    var toolName: String
    var timestamp: Date = Date()
    var success: Bool
    var summary: String
    var durationMs: Int?
    var threadID: UUID?
}
