import Foundation

// MARK: - Claw / IM channel profile

enum ClawPlatform: String, Codable, CaseIterable, Identifiable {
    case feishu
    case lark
    case wechat
    case openclaw

    var id: String { rawValue }

    var label: String {
        switch self {
        case .feishu:   return "飞书"
        case .lark:     return "Lark"
        case .wechat:   return "微信"
        case .openclaw: return "OpenClaw"
        }
    }
}

struct ClawChannel: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var platform: ClawPlatform
    var label: String
    var agentName: String = "助手"
    var personality: String = "专业、简洁、友好"
    var replyRules: String = "用中文回复；不确定时先澄清。"
    var workspacePath: String?
    var modelRaw: String?
    var enabled: Bool = true
    var mirrorToGUI: Bool = true
    var createdAt: Date = Date()
    /// Optional scheduled prompts for this channel.
    var tasks: [ClawChannelTask] = []
    /// Debug thread id in main GUI.
    var debugThreadId: UUID?

    var systemPersona: String {
        """
        [IM Agent Profile]
        Name: \(agentName)
        Personality: \(personality)
        Reply rules: \(replyRules)
        """
    }
}

struct ClawChannelTask: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var name: String
    var prompt: String
    var recurrence: Recurrence
    var enabled: Bool = true
}

struct IMMirrorEntry: Identifiable, Equatable {
    let id = UUID()
    let channelLabel: String
    let userId: String
    let text: String
    let direction: Direction
    let timestamp: Date

    enum Direction: String {
        case inbound, outbound
    }
}
