import Foundation

// MARK: - Slash commands

enum SlashCommand: String, CaseIterable, Identifiable {
    case plan
    case goal
    case review
    case compact
    case fork
    case archive
    case restore
    case interrupt
    case btw

    var id: String { rawValue }

    var trigger: String { "/" + rawValue }

    var label: String {
        switch self {
        case .plan:      return "计划模式"
        case .goal:      return "设置目标"
        case .review:    return "代码审查"
        case .compact:   return "压缩上下文"
        case .fork:      return "分叉对话"
        case .archive:   return "归档"
        case .restore:   return "恢复归档"
        case .interrupt: return "中断"
        case .btw:       return "旁路对话"
        }
    }

    var detail: String {
        switch self {
        case .plan:      return "切换到 Plan 模式并打开计划面板"
        case .goal:      return "/goal <文本> 或 /goal clear"
        case .review:    return "审查未提交变更 (/review uncommitted)"
        case .compact:   return "立即压缩对话上下文"
        case .fork:      return "复制当前对话为新分支"
        case .archive:   return "归档当前对话"
        case .restore:   return "从归档恢复对话"
        case .interrupt: return "中断正在运行的 Agent"
        case .btw:       return "打开继承上下文的旁路对话"
        }
    }

    static func match(_ input: String) -> (command: SlashCommand, args: String)? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return nil }
        let body = String(trimmed.dropFirst())
        let parts = body.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let head = parts.first else { return nil }
        let cmdName = String(head).lowercased()
        let args = parts.count > 1 ? String(parts[1]) : ""
        if let cmd = SlashCommand(rawValue: cmdName) {
            return (cmd, args)
        }
        if cmdName.hasPrefix("skill:") {
            return nil // handled separately via SkillDiscovery
        }
        return nil
    }

    static func suggestions(for query: String, skills: [DiscoveredSkill] = []) -> [SlashSuggestion] {
        let q = query.lowercased().dropFirst() // after /
        var items: [SlashSuggestion] = SlashCommand.allCases.compactMap { cmd in
            let name = cmd.rawValue
            guard q.isEmpty || name.hasPrefix(q) || cmd.label.contains(String(q)) else { return nil }
            return SlashSuggestion(trigger: cmd.trigger, label: cmd.label, detail: cmd.detail)
        }
        for skill in skills {
            let trigger = "/skill:\(skill.name)"
            if q.isEmpty || trigger.dropFirst().hasPrefix(q) || skill.name.lowercased().hasPrefix(q) {
                items.append(SlashSuggestion(trigger: trigger, label: skill.name, detail: skill.summary))
            }
        }
        return items
    }
}

struct SlashSuggestion: Identifiable, Equatable {
    let id: String
    let trigger: String
    let label: String
    let detail: String

    init(trigger: String, label: String, detail: String) {
        self.id = trigger
        self.trigger = trigger
        self.label = label
        self.detail = detail
    }
}
