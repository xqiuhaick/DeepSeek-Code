import Foundation
import Observation

// MARK: - Claw channel management + IM mirroring

@Observable
@MainActor
final class ClawService {
    var channels: [ClawChannel] = []
    var mirrorLog: [IMMirrorEntry] = []
    private let mirrorCap = 200

    init() {
        channels = Persistence.loadClawChannels()
    }

    func save() {
        Persistence.saveClawChannels(channels)
    }

    func channel(for platform: ClawPlatform) -> ClawChannel? {
        channels.first { $0.platform == platform && $0.enabled }
    }

    func upsertDefault(for platform: ClawPlatform, label: String) -> ClawChannel {
        if let idx = channels.firstIndex(where: { $0.platform == platform }) {
            channels[idx].label = label
            channels[idx].enabled = true
            save()
            return channels[idx]
        }
        let ch = ClawChannel(platform: platform, label: label)
        channels.append(ch)
        save()
        return ch
    }

    func mirror(channel: ClawChannel?, userId: String, text: String, direction: IMMirrorEntry.Direction) {
        guard channel?.mirrorToGUI != false else { return }
        let entry = IMMirrorEntry(
            channelLabel: channel?.label ?? "IM",
            userId: userId,
            text: text,
            direction: direction,
            timestamp: Date()
        )
        mirrorLog.append(entry)
        if mirrorLog.count > mirrorCap {
            mirrorLog.removeFirst(mirrorLog.count - mirrorCap)
        }
    }

    /// Handle IM slash commands (/clear, /help, /model).
    func handleSlash(_ text: String, channel: ClawChannel?) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch trimmed {
        case "/clear", "/reset":
            return "__CLEAR_THREAD__"
        case "/help":
            return """
            可用命令：
            /clear — 清空对话上下文
            /help — 显示帮助
            /model — 显示当前模型
            """
        case "/model":
            if let m = channel?.modelRaw { return "当前模型：\(m)" }
            return "当前模型：默认（DeepSeek V4 Flash）"
        default:
            return nil
        }
    }
}
