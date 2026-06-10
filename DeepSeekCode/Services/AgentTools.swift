import Foundation

// MARK: - Tool specifications
// JSON function schemas advertised to the DeepSeek API (OpenAI-compatible
// function calling). Kept in one place so the executor and the API stay in sync.

enum AgentTools {

    /// The `tools` array sent with each request, as plain JSON-serialisable values.
    static func specs(
        computerUseEnabled: Bool = true,
        webToolsEnabled: Bool = true,
        mcpTools: [[String: Any]] = []
    ) -> [[String: Any]] {
        var list: [[String: Any]] = [
            function(
                name: ToolKind.readFile.rawValue,
                description: "Read the contents of a text file in the workspace. Returns the file with line numbers.",
                properties: [
                    "path": ["type": "string", "description": "Path to the file, relative to the workspace root."]
                ],
                required: ["path"]
            ),
            function(
                name: ToolKind.writeFile.rawValue,
                description: "Create a new file or overwrite an existing file with the given contents.",
                properties: [
                    "path": ["type": "string", "description": "Path to the file, relative to the workspace root."],
                    "content": ["type": "string", "description": "The full new contents of the file."]
                ],
                required: ["path", "content"]
            ),
            function(
                name: ToolKind.editFile.rawValue,
                description: "Replace an exact substring in a file. `old_string` must appear exactly once. Use for surgical edits.",
                properties: [
                    "path": ["type": "string", "description": "Path to the file, relative to the workspace root."],
                    "old_string": ["type": "string", "description": "The exact text to replace (must be unique in the file)."],
                    "new_string": ["type": "string", "description": "The replacement text."]
                ],
                required: ["path", "old_string", "new_string"]
            ),
            function(
                name: ToolKind.listDir.rawValue,
                description: "List the files and directories at a path in the workspace.",
                properties: [
                    "path": ["type": "string", "description": "Directory path relative to the workspace root. Use \".\" for the root."]
                ],
                required: []
            ),
            function(
                name: ToolKind.runCommand.rawValue,
                description: "Run a shell command in the workspace directory and return its combined stdout/stderr. Use for builds, tests, git, etc.",
                properties: [
                    "command": ["type": "string", "description": "The shell command to execute."]
                ],
                required: ["command"]
            ),
            function(
                name: ToolKind.grep.rawValue,
                description: "Search the workspace for a regular expression and return matching lines with file:line locations.",
                properties: [
                    "pattern": ["type": "string", "description": "Regular expression to search for."],
                    "path": ["type": "string", "description": "Optional subdirectory or file to limit the search to."]
                ],
                required: ["pattern"]
            ),
            function(
                name: ToolKind.updatePlan.rawValue,
                description: "Replace the current todo list shown in the right-hand 计划 panel. Required for any multi-step plan or roadmap; mark items in_progress and completed as you go.",
                properties: [
                    "todos": [
                        "type": "array",
                        "description": "The full ordered list of todos.",
                        "items": [
                            "type": "object",
                            "properties": [
                                "title": ["type": "string"],
                                "status": ["type": "string", "enum": ["pending", "in_progress", "completed"]]
                            ],
                            "required": ["title", "status"]
                        ]
                    ]
                ],
                required: ["todos"]
            )
        ]
        if webToolsEnabled {
            list.append(function(
                name: ToolKind.webFetch.rawValue,
                description: "Fetch a URL and return its text content (HTML/JSON/text).",
                properties: [
                    "url": ["type": "string", "description": "HTTP or HTTPS URL to fetch."]
                ],
                required: ["url"]
            ))
            list.append(function(
                name: ToolKind.webSearch.rawValue,
                description: "Search the web and return a list of result titles and URLs.",
                properties: [
                    "query": ["type": "string", "description": "Search query."]
                ],
                required: ["query"]
            ))
        }
        if computerUseEnabled {
            list.append(function(
                name: ToolKind.computerUse.rawValue,
                description: """
                Control the user's Mac through OpenClaw Computer Use: open apps, browse the web, \
                search the system, click UI elements, read the screen, and run desktop automation. \
                Use for tasks that need GUI interaction beyond workspace files and shell. \
                Requires OpenClaw Gateway running locally. Always describe the goal clearly in `task`.
                """,
                properties: [
                    "task": ["type": "string", "description": "Natural-language instruction for what to do on the computer."]
                ],
                required: ["task"]
            ))
        }
        list.append(contentsOf: mcpTools)
        return list
    }

    static func memoryAndDelegateSpecs() -> [[String: Any]] {
        [
            function(name: "memory_read", description: "Read a value from cross-session memory.",
                     properties: ["key": ["type": "string"]], required: ["key"]),
            function(name: "memory_write", description: "Store a value in cross-session memory.",
                     properties: ["key": ["type": "string"], "value": ["type": "string"]], required: ["key", "value"]),
            function(name: "memory_list", description: "List all memory keys.",
                     properties: [:], required: []),
            function(name: "delegate_task", description: "Delegate a focused sub-task (single-step subagent).",
                     properties: ["task": ["type": "string"]], required: ["task"])
        ]
    }

    private static func function(
        name: String,
        description: String,
        properties: [String: Any],
        required: [String]
    ) -> [String: Any] {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": [
                    "type": "object",
                    "properties": properties,
                    "required": required
                ]
            ]
        ]
    }
}

// MARK: - API-safe function names (DeepSeek: ^[a-zA-Z0-9_-]+$)

enum APIFunctionNaming {
    static func sanitize(_ name: String) -> String {
        let stripped = stripYAMLQuotes(name.trimmingCharacters(in: .whitespacesAndNewlines))
        let mapped = stripped.map { ch -> Character in
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "-" { return ch }
            return "_"
        }
        let result = String(mapped)
        return result.isEmpty ? "unnamed" : result
    }

    static func skillToolName(_ skill: String) -> String {
        "skill_\(sanitize(skill).lowercased())"
    }

    static func mcpToolName(server: String, tool: String) -> String {
        "mcp_\(sanitize(server))_\(sanitize(tool))"
    }

    static func stripYAMLQuotes(_ value: String) -> String {
        var s = value
        while (s.hasPrefix("\"") && s.hasSuffix("\"")) || (s.hasPrefix("'") && s.hasSuffix("'")) {
            s = String(s.dropFirst().dropLast())
        }
        return s
    }
}
