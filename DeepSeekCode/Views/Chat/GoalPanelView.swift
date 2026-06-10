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

            VStack(alignment: .leading, spacing: 10) {
                TextField("长期目标…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .lineLimit(3...8)
                    .onAppear { draft = thread.goal ?? "" }

                HStack {
                    Button("保存") {
                        thread.goal = draft.isEmpty ? nil : draft
                        appState.persist()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button(thread.goalPaused ? "恢复" : "暂停") {
                        thread.goalPaused.toggle()
                        appState.persist()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    Button("清除") {
                        draft = ""
                        thread.goal = nil
                        appState.persist()
                    }
                    .buttonStyle(.plain)
                    .controlSize(.small)
                }
            }
            .padding(12)

            Spacer(minLength: 0)
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 260, idealWidth: 280, maxWidth: 400))
        .background(Theme.panelBackground)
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
