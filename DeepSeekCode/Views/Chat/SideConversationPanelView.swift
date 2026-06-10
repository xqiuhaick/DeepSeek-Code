import SwiftUI

struct SideConversationPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var parentThread: ChatThread
    var embeddedInRail: Bool = false
    @State private var text = ""

    private var sideThread: ChatThread? {
        guard let id = appState.activeSideThreadId else { return nil }
        return appState.threads.first { $0.id == id }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !embeddedInRail {
                HStack {
                    Label("旁路对话", systemImage: "bubble.left.and.bubble.right")
                        .font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Button { appState.closeSidePanel() } label: {
                        Image(systemName: "xmark").font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider()
            }

            if let side = sideThread {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(side.messages.suffix(20)) { msg in
                            HStack {
                                if msg.role == .user { Spacer() }
                                Text(msg.content)
                                    .font(.system(size: 12))
                                    .padding(8)
                                    .background(msg.role == .user ? Theme.accent.opacity(0.15) : Theme.subtleFill,
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .frame(maxWidth: 240, alignment: msg.role == .user ? .trailing : .leading)
                                if msg.role != .user { Spacer() }
                            }
                        }
                    }
                    .padding(10)
                }
                HStack {
                    TextField("旁路输入 /btw …", text: $text)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    Button("发送") {
                        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        text = ""
                        appState.sendMessage(t, in: side)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(10)
            } else {
                Text("使用 /btw 开启旁路对话")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 280, idealWidth: 300, maxWidth: 400))
        .background(embeddedInRail ? Theme.panelBackground : Theme.panelBackground)
    }
}
