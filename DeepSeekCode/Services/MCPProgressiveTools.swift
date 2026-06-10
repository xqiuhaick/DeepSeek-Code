import Foundation

// MARK: - MCP progressive discovery (mcp_search / mcp_describe / mcp_call / mcp_refresh_catalog)

@MainActor
enum MCPProgressiveTools {
    static let searchThreshold = 12

    static func shouldUseProgressiveDiscovery(toolCount: Int) -> Bool {
        toolCount >= searchThreshold
    }

    static func toolSpecs() -> [[String: Any]] {
        [
            AgentTools.functionSpec(
                name: "mcp_search",
                description: "Search the MCP tool catalog by keyword when there are many MCP servers. Returns matching tool names with scores.",
                properties: [
                    "query": ["type": "string", "description": "Search keyword or natural-language intent."],
                    "topK": ["type": "number", "description": "Max results (default 5)."]
                ],
                required: ["query"]
            ),
            AgentTools.functionSpec(
                name: "mcp_describe",
                description: "Get full description and input schema for an MCP tool before calling it.",
                properties: [
                    "server": ["type": "string"],
                    "tool": ["type": "string"]
                ],
                required: ["server", "tool"]
            ),
            AgentTools.functionSpec(
                name: "mcp_call",
                description: "Call an MCP tool by server and tool name with JSON arguments. Use after mcp_search/mcp_describe when catalog is large.",
                properties: [
                    "server": ["type": "string", "description": "MCP server id"],
                    "tool": ["type": "string", "description": "Tool name on that server"],
                    "arguments": ["type": "object", "description": "Tool arguments object"]
                ],
                required: ["server", "tool"]
            ),
            AgentTools.functionSpec(
                name: "mcp_refresh_catalog",
                description: "Refresh the MCP tool catalog after config changes or server restarts.",
                properties: [:],
                required: []
            )
        ]
    }

    static func search(query: String, topK: Int = 5) async -> ToolResult {
        let q = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let tools = await MCPService.shared.allTools()
        let terms = tokenize(q)
        var scored: [(MCPToolDescriptor, Double)] = []
        for tool in tools {
            let score = scoreTool(tool, terms: terms, query: q)
            if score > 0.05 { scored.append((tool, score)) }
        }
        scored.sort { $0.1 > $1.1 }
        let hits = Array(scored.prefix(max(1, topK)))
        if hits.isEmpty {
            return ToolResult(success: true, llmText: "No MCP tools match \"\(query)\".",
                              summary: "无匹配", detail: nil, diffText: nil)
        }
        let text = hits.map { pair in
            let t = pair.0
            return String(format: "- mcp_%@_%@ (%.2f): %@", t.serverName, t.name, pair.1, t.description)
        }.joined(separator: "\n")
        return ToolResult(success: true, llmText: text, summary: "MCP search · \(hits.count)", detail: nil, diffText: nil)
    }

    static func describe(server: String, tool: String) async -> ToolResult {
        let tools = await MCPService.shared.allTools()
        guard let hit = tools.first(where: { $0.serverName == server && $0.name == tool }) else {
            return ToolResult(success: false, llmText: "Tool not found: \(server)/\(tool)",
                              summary: "未找到", detail: nil, diffText: nil)
        }
        var schemaText = ""
        if let schema = hit.inputSchema,
           let data = try? JSONSerialization.data(withJSONObject: schema, options: [.prettyPrinted]),
           let s = String(data: data, encoding: .utf8) {
            schemaText = "\nInput schema:\n\(s)"
        }
        let text = """
        Server: \(hit.serverName)
        Tool: \(hit.name)
        Call as: mcp_call(server="\(hit.serverName)", tool="\(hit.name)", arguments={...})
        Description: \(hit.description)\(schemaText)
        """
        return ToolResult(success: true, llmText: text, summary: "MCP describe", detail: nil, diffText: nil)
    }

    static func call(server: String, tool: String, arguments: [String: Any], workspace: String?) async -> ToolResult {
        await MCPService.shared.callTool(serverName: server, toolName: tool, arguments: arguments, workspace: workspace)
    }

    static func refreshCatalog() async -> ToolResult {
        let tools = await MCPService.shared.refreshCatalog()
        let serverCount = MCPService.shared.diagnostics.serverCount
        let text = "MCP catalog refreshed: \(tools.count) tools from \(serverCount) servers."
        return ToolResult(success: true, llmText: text, summary: "MCP refresh · \(tools.count)", detail: nil, diffText: nil)
    }

    // MARK: - Scoring

    private static func tokenize(_ text: String) -> [String] {
        var tokens: [String] = []
        let latin = text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        tokens.append(contentsOf: latin)
        for char in text {
            if let scalar = char.unicodeScalars.first,
               scalar.value >= 0x4E00, scalar.value <= 0x9FFF {
                tokens.append(String(char))
            }
        }
        return tokens
    }

    private static func scoreTool(_ tool: MCPToolDescriptor, terms: [String], query: String) -> Double {
        let haystack = "\(tool.serverName) \(tool.name) \(tool.description)".lowercased()
        if haystack.contains(query) { return 1.0 }
        guard !terms.isEmpty else { return 0 }
        var hits = 0
        for term in terms {
            if haystack.contains(term) { hits += 1 }
        }
        return Double(hits) / Double(terms.count)
    }
}

extension AgentTools {
    static func functionSpec(name: String, description: String, properties: [String: Any], required: [String]) -> [String: Any] {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": ["type": "object", "properties": properties, "required": required]
            ]
        ]
    }
}
