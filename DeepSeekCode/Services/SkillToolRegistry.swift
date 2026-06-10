import Foundation

// MARK: - Register discovered skills as agent-callable tools

struct SkillToolDescriptor: Identifiable {
    var id: String { name }
    var name: String
    var summary: String
    var skillPath: String
}

enum SkillToolRegistry {
    static func descriptors(workspacePath: String? = nil, extraRoots: [String] = []) -> [SkillToolDescriptor] {
        SkillDiscovery.discover(workspacePath: workspacePath, extraRoots: extraRoots).map {
            SkillToolDescriptor(name: APIFunctionNaming.skillToolName($0.name), summary: $0.summary, skillPath: $0.path)
        }
    }

    static func toolSpecs(workspacePath: String? = nil, extraRoots: [String] = []) -> [[String: Any]] {
        descriptors(workspacePath: workspacePath, extraRoots: extraRoots).map { d in
            [
                "type": "function",
                "function": [
                    "name": d.name,
                    "description": "[Skill] \(d.summary)",
                    "parameters": [
                        "type": "object",
                        "properties": [
                            "task": ["type": "string", "description": "What to do using this skill."]
                        ],
                        "required": ["task"]
                    ]
                ]
            ]
        }
    }

    static func execute(name: String, task: String, workspacePath: String? = nil, extraRoots: [String] = []) -> ToolResult {
        let apiSuffix = name.hasPrefix("skill_") ? String(name.dropFirst(6)) : name
        let discovered = SkillDiscovery.discover(workspacePath: workspacePath, extraRoots: extraRoots)
        let skillName = discovered.first(where: {
            APIFunctionNaming.skillToolName($0.name) == name
                || APIFunctionNaming.sanitize($0.name).lowercased() == apiSuffix.lowercased()
        })?.name ?? apiSuffix
        guard let prompt = SkillDiscovery.loadSkillPrompt(name: skillName, workspacePath: workspacePath, extraRoots: extraRoots) else {
            return ToolResult(success: false, llmText: "Skill not found: \(skillName)",
                              summary: "Skill 未找到", detail: nil, diffText: nil)
        }
        let text = """
        [Skill: \(skillName)]
        \(prompt)

        ---
        User task: \(task)
        """
        return ToolResult(success: true, llmText: text, summary: "Skill \(skillName)", detail: nil, diffText: nil)
    }

}
