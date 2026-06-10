import SwiftUI

struct GoalPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    var embeddedInRail: Bool = false
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if embeddedInRail {
                embeddedChrome
                Divider().opacity(0.5)
            } else {
                standaloneHeader
                Divider()
            }

            goalSection
                .padding(12)

            Divider().opacity(0.5)

            TodoPanelView(thread: thread, embeddedInGoal: true)
                .frame(maxHeight: .infinity)
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 260, idealWidth: 280, maxWidth: 400))
        .background(Theme.panelBackground)
    }

    private var goalSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("长期目标")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            TextField("描述本对话要达成的长期目标…", text: $draft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(2...5)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Theme.sidebarBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(Theme.hairline, lineWidth: 1)
                )
                .onAppear { draft = thread.goal ?? "" }

            HStack(spacing: 8) {
                Button("保存") {
                    thread.goal = draft.isEmpty ? nil : draft
                    appState.persist()
                }
                .buttonStyle(ApprovalSecondaryButtonStyle())
                Button(thread.goalPaused ? "恢复" : "暂停") {
                    thread.goalPaused.toggle()
                    appState.persist()
                }
                .buttonStyle(ApprovalSecondaryButtonStyle())
                Button("清除") {
                    draft = ""
                    thread.goal = nil
                    appState.persist()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
    }

    private var embeddedChrome: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "target")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("目标")
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.subtleFill, in: Capsule())

            if thread.goalPaused {
                Text("已暂停")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }

            if !thread.todos.isEmpty {
                Text("\(thread.todos.filter { $0.status == .completed }.count)/\(thread.todos.count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button {
                withAnimation(.easeOut(duration: 0.18)) { appState.closeActiveRightTool() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("关闭目标")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.rightToolRailSurface)
    }

    private var standaloneHeader: some View {
        HStack {
            Label("目标", systemImage: "target")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            if thread.goalPaused {
                Text("已暂停").font(.system(size: 10)).foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
