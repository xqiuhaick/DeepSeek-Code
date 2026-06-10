import SwiftUI

enum RightToolKind: String, CaseIterable, Identifiable {
    case files
    case browser
    case review
    case goal
    case terminal

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .files:       return "folder"
        case .browser:     return "globe"
        case .review:      return "plus.square"
        case .goal:        return "target"
        case .terminal:    return "terminal"
        }
    }

    var title: String {
        switch self {
        case .files:       return "文件"
        case .browser:     return "浏览器"
        case .review:      return "审查"
        case .goal:        return "目标"
        case .terminal:    return "终端"
        }
    }

    var subtitle: String {
        switch self {
        case .files:       return "浏览项目文件"
        case .browser:     return "打开网站"
        case .review:      return "查看变更与审查问题"
        case .goal:        return "长期目标与任务计划"
        case .terminal:    return "运行 shell 命令"
        }
    }

    var shortcut: String? {
        switch self {
        case .files:    return "⌘P"
        case .browser:  return "⌘T"
        case .review:   return "⌃⇧G"
        case .terminal: return "⌃`"
        default:        return nil
        }
    }

    /// Tools that ship their own top chrome when expanded in the rail.
    var hasEmbeddedChrome: Bool {
        switch self {
        case .browser, .review, .goal, .terminal, .files: return true
        default: return false
        }
    }
}

struct RightToolRailView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread

    private var expandedTool: RightToolKind? { appState.activeRightTool }

    var body: some View {
        VStack(spacing: 0) {
            if let tool = expandedTool {
                expandedContent(tool: tool)
            } else {
                cardList
            }
        }
        .frame(width: appState.rightToolRailWidth)
        .frame(maxHeight: .infinity)
        .background(Theme.rightToolRailSurface)
        .animation(.easeOut(duration: 0.18), value: expandedTool?.id)
        .animation(.easeOut(duration: 0.18), value: appState.rightToolRailWidth)
    }

    // MARK: - Collapsed (card launcher)

    private var cardList: some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(RightToolKind.allCases) { tool in
                    ToolRailCard(
                        tool: tool,
                        isActive: appState.isRightToolActive(tool),
                        badge: badge(for: tool)
                    ) {
                        appState.toggleRightTool(tool, in: thread)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
        }
        .background(Theme.rightToolRailSurface)
    }

    // MARK: - Expanded (in-place panel)

    @ViewBuilder
    private func expandedContent(tool: RightToolKind) -> some View {
        Group {
            switch tool {
            case .files:
                FilesRailPanelView(thread: thread)
            case .browser:
                BrowserPanelView(thread: thread, embeddedInRail: true)
            case .review:
                ReviewRailPanelView(thread: thread)
            case .goal:
                GoalPanelView(thread: thread, embeddedInRail: true)
            case .terminal:
                TerminalPanelView(thread: thread, embeddedInRail: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panelBackground)
    }

    private func badge(for tool: RightToolKind) -> Int? {
        switch tool {
        case .review:
            let count = thread.changedFileCount + thread.reviewFindings.count
            return count > 0 ? count : nil
        case .goal:
            let open = thread.todos.filter { $0.status != .completed }.count
            return open > 0 ? open : nil
        default:
            return nil
        }
    }
}

extension Notification.Name {
    static let rightRailReloadFileTree = Notification.Name("rightRailReloadFileTree")
}

// MARK: - Card (Codex-style vertical launcher)

private struct ToolRailCard: View {
    let tool: RightToolKind
    let isActive: Bool
    var badge: Int?
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 0) {
                    Spacer(minLength: 8)

                    Image(systemName: tool.icon)
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, 14)

                    Text(tool.title)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.bottom, 4)

                    Text(tool.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .padding(.horizontal, 8)

                    Spacer(minLength: 8)

                    if let shortcut = tool.shortcut {
                        Text(shortcut)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.tertiary)
                            .padding(.bottom, 4)
                    } else {
                        Color.clear.frame(height: 18)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: 132)

                if let badge, badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accent, in: Capsule())
                        .padding(10)
                }
            }
            .background(cardBackground, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isActive ? Theme.hairline : Color.clear, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var cardBackground: Color {
        if isActive { return Theme.sidebarRowSelected }
        if hovering { return Theme.sidebarRowHover.opacity(0.85) }
        return Theme.rightToolRailCardFill
    }
}
