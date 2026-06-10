import Foundation

// MARK: - MCP client (stdio + streamable-http, persistent sessions)

struct MCPServerConfig: Codable, Identifiable, Hashable {
    var id: String { name }
    var name: String
    var transport: MCPTransportKind = .stdio
    var command: String?
    var args: [String] = []
    var url: String?
    var headers: [String: String]?
    var env: [String: String]?
    var enabled: Bool = true
    var trustScope: String = "workspace"
    var trustedWorkspaceRoots: [String] = []
    var timeoutMs: Int = 30_000
}

struct MCPToolDescriptor: Identifiable, Hashable {
    var id: String { "\(serverName):\(name)" }
    var serverName: String
    var name: String
    var description: String
    var inputSchema: [String: Any]?

    func hash(into hasher: inout Hasher) {
        hasher.combine(serverName)
        hasher.combine(name)
    }

    static func == (lhs: MCPToolDescriptor, rhs: MCPToolDescriptor) -> Bool {
        lhs.serverName == rhs.serverName && lhs.name == rhs.name
    }
}

struct MCPDiagnostics: Sendable {
    var serverCount: Int = 0
    var toolCount: Int = 0
    var lastRefresh: Date?
    var lastError: String?
    var serverHealth: [String: String] = [:]
}

@MainActor
final class MCPService {
    static let shared = MCPService()

    var servers: [MCPServerConfig] = []
    private var toolCache: [MCPToolDescriptor] = []
    private var sessions: [String: MCPTransportSession] = [:]
    var diagnostics = MCPDiagnostics()

    private init() {
        reloadConfig()
    }

    func configURL() -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let kun = home.appendingPathComponent(".kun/mcp.json")
        if FileManager.default.fileExists(atPath: kun.path) { return kun }
        let gui = home.appendingPathComponent(".deepseekgui/mcp.json")
        if FileManager.default.fileExists(atPath: gui.path) { return gui }
        return home.appendingPathComponent(".deepseekcode/mcp.json")
    }

    func reloadConfig() {
        closeAllSessions()
        toolCache = []
        let url = configURL()
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let mcpServers = root["mcpServers"] as? [String: Any] else {
            servers = []
            diagnostics = MCPDiagnostics()
            return
        }
        servers = mcpServers.compactMap { key, value in
            parseServer(name: key, dict: value as? [String: Any] ?? [:])
        }.sorted { $0.name < $1.name }
    }

    func saveConfig(_ newServers: [MCPServerConfig]) throws {
        let url = configURL()
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var mcpServers: [String: Any] = [:]
        for server in newServers {
            mcpServers[server.name] = server.toJSONDict()
        }
        let root: [String: Any] = ["mcpServers": mcpServers]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: url, options: .atomic)
        servers = newServers.sorted { $0.name < $1.name }
        invalidateCache()
    }

    func invalidateCache() {
        closeAllSessions()
        toolCache = []
        diagnostics.lastRefresh = nil
    }

    func refreshCatalog() async -> [MCPToolDescriptor] {
        closeAllSessions()
        toolCache = []
        return await allTools(forceRefresh: true)
    }

    func allTools(forceRefresh: Bool = false) async -> [MCPToolDescriptor] {
        if !forceRefresh, !toolCache.isEmpty { return toolCache }
        var all: [MCPToolDescriptor] = []
        var health: [String: String] = [:]
        var lastError: String?
        for server in servers where server.enabled {
            do {
                let tools = try await listTools(server: server)
                all.append(contentsOf: tools)
                health[server.name] = "ok (\(tools.count) tools)"
            } catch {
                health[server.name] = "error: \(error.localizedDescription)"
                lastError = "\(server.name): \(error.localizedDescription)"
            }
        }
        toolCache = all
        diagnostics = MCPDiagnostics(
            serverCount: servers.filter(\.enabled).count,
            toolCount: all.count,
            lastRefresh: Date(),
            lastError: lastError,
            serverHealth: health
        )
        return all
    }

    func isServerTrusted(_ server: MCPServerConfig, workspace: String?) -> Bool {
        if server.trustScope == "user" { return true }
        guard let ws = workspace, !ws.isEmpty else { return false }
        if server.trustedWorkspaceRoots.isEmpty { return true }
        let normalized = (ws as NSString).standardizingPath
        return server.trustedWorkspaceRoots.contains { root in
            let r = (root as NSString).standardizingPath
            return normalized == r || normalized.hasPrefix(r + "/")
        }
    }

    func resolveMCPTool(apiName: String) -> (serverName: String, toolName: String)? {
        guard apiName.hasPrefix("mcp_") else { return nil }
        for t in toolCache where APIFunctionNaming.mcpToolName(server: t.serverName, tool: t.name) == apiName {
            return (t.serverName, t.name)
        }
        return nil
    }

    func callTool(serverName: String, toolName: String, arguments: [String: Any], workspace: String? = nil) async -> ToolResult {
        guard let server = servers.first(where: { $0.name == serverName && $0.enabled }) else {
            return ToolResult(success: false, llmText: "MCP server not found: \(serverName)",
                              summary: "MCP 未找到", detail: nil, diffText: nil)
        }
        if !isServerTrusted(server, workspace: workspace) {
            return ToolResult(success: false, llmText: "MCP server \(serverName) is not trusted for this workspace.",
                              summary: "MCP 未授权", detail: nil, diffText: nil)
        }
        let payload: [String: Any] = ["name": toolName, "arguments": arguments]
        do {
            let session = try await session(for: server)
            let response = try await session.request(method: "tools/call", params: payload)
            let text = extractMCPText(response)
            let compressed = TokenEconomy.compressToolResult(text)
            return ToolResult(success: true, llmText: compressed,
                              summary: "MCP \(serverName)/\(toolName)", detail: nil, diffText: nil)
        } catch {
            sessions.removeValue(forKey: server.name)
            return ToolResult(success: false, llmText: "MCP call failed: \(error.localizedDescription)",
                              summary: "MCP 调用失败", detail: nil, diffText: nil)
        }
    }

    func toolSpecsForAPI(workspace: String? = nil) async -> [[String: Any]] {
        let tools = await allTools()
        return tools.compactMap { t in
            guard let server = servers.first(where: { $0.name == t.serverName }),
                  isServerTrusted(server, workspace: workspace) else { return nil }
            var parameters = t.inputSchema ?? [
                "type": "object",
                "properties": ["input": ["type": "string", "description": "JSON arguments for the MCP tool"]] as [String: Any],
                "required": ["input"]
            ] as [String: Any]
            if parameters["type"] == nil { parameters["type"] = "object" }
            return [
                "type": "function",
                "function": [
                    "name": APIFunctionNaming.mcpToolName(server: t.serverName, tool: t.name),
                    "description": "[MCP \(t.serverName)] \(t.description)",
                    "parameters": parameters
                ] as [String: Any]
            ]
        }
    }

    // MARK: - Private

    private func parseServer(name: String, dict: [String: Any]) -> MCPServerConfig? {
        let disabled = dict["disabled"] as? Bool ?? false
        let enabled = dict["enabled"] as? Bool ?? !disabled
        var transport: MCPTransportKind = .stdio
        if let t = dict["transport"] as? String, let parsed = MCPTransportKind(rawValue: t) {
            transport = parsed
        } else if dict["url"] != nil {
            transport = .streamableHTTP
        }
        let command = dict["command"] as? String
        if transport == .stdio && (command == nil || command?.isEmpty == true) { return nil }
        if (transport == .streamableHTTP || transport == .sse) && dict["url"] == nil { return nil }

        return MCPServerConfig(
            name: name,
            transport: transport,
            command: command,
            args: dict["args"] as? [String] ?? [],
            url: dict["url"] as? String,
            headers: dict["headers"] as? [String: String],
            env: dict["env"] as? [String: String],
            enabled: enabled,
            trustScope: dict["trustScope"] as? String ?? "workspace",
            trustedWorkspaceRoots: dict["trustedWorkspaceRoots"] as? [String] ?? [],
            timeoutMs: dict["timeoutMs"] as? Int ?? 30_000
        )
    }

    private func session(for server: MCPServerConfig) async throws -> MCPTransportSession {
        if let existing = sessions[server.name] {
            return existing
        }
        let session = MCPTransportFactory.makeSession(for: server)
        try await session.initialize()
        sessions[server.name] = session
        return session
    }

    private func closeAllSessions() {
        for (_, session) in sessions { session.close() }
        sessions.removeAll()
    }

    private func listTools(server: MCPServerConfig) async throws -> [MCPToolDescriptor] {
        let session = try await session(for: server)
        var all: [MCPToolDescriptor] = []
        var cursor: String?
        repeat {
            var params: [String: Any] = [:]
            if let cursor { params["cursor"] = cursor }
            let response = try await session.request(method: "tools/list", params: params)
            guard let result = response["result"] as? [String: Any],
                  let tools = result["tools"] as? [[String: Any]] else { break }
            all.append(contentsOf: tools.compactMap { dict in
                guard let name = dict["name"] as? String else { return nil }
                let desc = dict["description"] as? String ?? name
                let schema = dict["inputSchema"] as? [String: Any]
                return MCPToolDescriptor(serverName: server.name, name: name, description: desc, inputSchema: schema)
            })
            cursor = result["nextCursor"] as? String
        } while cursor != nil
        return all
    }

    private func extractMCPText(_ response: [String: Any]) -> String {
        if let error = response["error"] as? String { return "MCP error: \(error)" }
        guard let result = response["result"] as? [String: Any],
              let content = result["content"] as? [[String: Any]] else {
            return String(describing: response)
        }
        return content.compactMap { item -> String? in
            if let text = item["text"] as? String { return text }
            return nil
        }.joined(separator: "\n")
    }
}

extension MCPServerConfig {
    func toJSONDict() -> [String: Any] {
        var dict: [String: Any] = [
            "transport": transport.rawValue,
            "enabled": enabled,
            "trustScope": trustScope,
            "timeoutMs": timeoutMs
        ]
        if let command { dict["command"] = command }
        if !args.isEmpty { dict["args"] = args }
        if let url { dict["url"] = url }
        if let headers, !headers.isEmpty { dict["headers"] = headers }
        if let env, !env.isEmpty { dict["env"] = env }
        if !trustedWorkspaceRoots.isEmpty { dict["trustedWorkspaceRoots"] = trustedWorkspaceRoots }
        if !enabled { dict["disabled"] = true }
        return dict
    }
}

/// Bundled MCP marketplace snippets (one-click install).
enum MCPMarketplaceTemplates {
    static func snippet(for id: String) -> (name: String, config: [String: Any])? {
        switch id {
        case "filesystem":
            return ("filesystem", [
                "transport": "stdio",
                "command": "npx",
                "args": ["-y", "@modelcontextprotocol/server-filesystem", NSHomeDirectory()]
            ])
        case "git":
            return ("git", [
                "transport": "stdio",
                "command": "npx",
                "args": ["-y", "@modelcontextprotocol/server-git"]
            ])
        case "browser":
            return ("browser", [
                "transport": "stdio",
                "command": "npx",
                "args": ["-y", "@modelcontextprotocol/server-puppeteer"]
            ])
        default:
            return nil
        }
    }

    @MainActor
    static func install(id: String) throws -> String {
        guard let template = snippet(for: id) else { return "未知模板" }
        var current = MCPService.shared.servers
        if current.contains(where: { $0.name == template.name }) {
            return "已存在：\(template.name)"
        }
        let server = MCPServerConfig(
            name: template.name,
            transport: .stdio,
            command: template.config["command"] as? String,
            args: template.config["args"] as? [String] ?? []
        )
        current.append(server)
        try MCPService.shared.saveConfig(current)
        return "已安装 MCP：\(template.name)"
    }
}
