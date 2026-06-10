import Foundation

enum ScheduleAgentTools {
    static func toolSpecs() -> [[String: Any]] {
        [
            AgentTools.functionSpec(
                name: "schedule_list",
                description: "List all scheduled automation tasks.",
                properties: [:],
                required: []
            ),
            AgentTools.functionSpec(
                name: "schedule_create",
                description: "Create a scheduled automation task.",
                properties: [
                    "name": ["type": "string"],
                    "prompt": ["type": "string"],
                    "recurrence": ["type": "string", "description": "hourly | daily | every_30m | at ISO8601"]
                ],
                required: ["name", "prompt", "recurrence"]
            )
        ]
    }

    @MainActor
    static func list(appState: AppState) -> ToolResult {
        let lines = appState.scheduledTasks.map { t in
            "- \(t.name) [\(t.enabled ? "on" : "off")] \(t.recurrence.label): \(t.prompt.prefix(80))"
        }
        let text = lines.isEmpty ? "No scheduled tasks." : lines.joined(separator: "\n")
        return ToolResult(success: true, llmText: text, summary: "Schedule list", detail: nil, diffText: nil)
    }

    @MainActor
    static func create(name: String, prompt: String, recurrence raw: String, appState: AppState) -> ToolResult {
        let recurrence: Recurrence
        switch raw.lowercased() {
        case "hourly": recurrence = .hourly
        case "daily": recurrence = .daily(hour: 9, minute: 0)
        case let r where r.hasPrefix("every_"):
            let n = Int(r.dropFirst(6).filter(\.isNumber)) ?? 30
            recurrence = .everyMinutes(n)
        default:
            if let date = ISO8601DateFormatter().date(from: raw) {
                recurrence = .at(date)
            } else {
                recurrence = .daily(hour: 9, minute: 0)
            }
        }
        var task = ScheduledTask(name: name, prompt: prompt, recurrence: recurrence)
        task.reschedule()
        appState.addScheduledTask(task)
        return ToolResult(success: true, llmText: "Created task \(name) (\(task.recurrence.label))",
                          summary: "Task created", detail: nil, diffText: nil)
    }
}
