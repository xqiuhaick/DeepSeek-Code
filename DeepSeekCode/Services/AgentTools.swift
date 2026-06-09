import Foundation

// MARK: - Tool specifications
// JSON function schemas advertised to the DeepSeek API (OpenAI-compatible
// function calling). Kept in one place so the executor and the API stay in sync.

enum AgentTools {

    /// The `tools` array sent with each request, as plain JSON-serialisable values.
    static var specs: [[String: Any]] {
        [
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
                description: "Replace the current todo list for this conversation. Use to track multi-step work; mark items in_progress and completed as you go.",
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
