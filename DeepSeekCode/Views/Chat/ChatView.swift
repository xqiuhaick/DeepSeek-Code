import SwiftUI

struct ChatView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread

    @State private var composerText = ""
    @State private var attachments: [ComposerAttachment] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    messageList
                    composer
                }

                if appState.showChangesPanel {
                    Divider().opacity(0.5)
                    ChangesPanelView(thread: thread)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                } else if appState.showPlanPanel {
                    Divider().opacity(0.5)
                    TodoPanelView(thread: thread)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Spacer()
                ToolbarIconButton(systemImage: "arrow.triangle.branch",
                                  active: appState.showChangesPanel,
                                  help: "变更面板") {
                    withAnimation(.easeOut(duration: 0.18)) {
                        appState.showChangesPanel.toggle()
                        if appState.showChangesPanel { appState.showPlanPanel = false }
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if thread.changedFileCount > 0 {
                        Text("\(thread.changedFileCount)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4).padding(.vertical, 1)
                            .background(Theme.accent, in: Capsule())
                            .offset(x: 4, y: -2)
                    }
                }
                ToolbarIconButton(systemImage: "sidebar.trailing",
                                  active: appState.showPlanPanel,
                                  help: "计划面板") {
                    withAnimation(.easeOut(duration: 0.18)) {
                        appState.showPlanPanel.toggle()
                        if appState.showPlanPanel { appState.showChangesPanel = false }
                    }
                }
            }
        }
        .background(Theme.appBackground)
    }

    // Centered floating composer.
    private var composer: some View {
        ComposerView(
            thread: thread,
            text: $composerText,
            attachments: $attachments,
            onSend: send,
            onCancel: { appState.cancelStreaming(in: thread) }
        )
        .frame(maxWidth: 780)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
    }

    // MARK: Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if thread.turns.isEmpty {
                        if thread.messages.isEmpty {
                            emptyState
                        } else {
                            ForEach(thread.messages) { message in
                                MessageRowView(message: message)
                                    .id(message.id)
                            }
                        }
                    }
                    if !thread.turns.isEmpty {
                        TurnTimelineView(turns: thread.turns, isStreaming: thread.isStreaming, thread: thread)
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.vertical, 20)
                // Match the composer's width/centering so message content lines up
                // with the input box's left and right edges.
                .frame(maxWidth: 780)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
            }
            .scrollContentBackground(.hidden)
            // The timeline rebuilds its whole `turns` array on every streamed token.
            // Scroll synchronously (no async defer, no animation) in the same update
            // so the bottom stays locked as content grows — async defers caused the
            // up/down bounce, and .defaultScrollAnchor reset to the top on rebuild.
            // The exact-height VStack makes scrollTo("bottom") land precisely.
            .onChange(of: thread.turns) {
                if thread.isStreaming { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            // A new turn or message (e.g. on send): animate the snap down even if the
            // user had scrolled up. Fires at most once per turn, so no churn.
            .onChange(of: thread.turns.count) {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: thread.messages.count) {
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    // MARK: Empty state

    private var emptyState: some View {
        VStack(spacing: 22) {
            Image(systemName: "sparkles")
                .font(.system(size: 28))
                .foregroundStyle(Theme.accent.opacity(0.8))
            Text("我们该做什么？")
                .font(.system(size: 30, weight: .semibold))

            if thread.workspacePath == nil {
                Button {
                    if let path = WorkspaceAccess.pickFolder() {
                        appState.setWorkspace(path, for: thread)
                    }
                } label: {
                    Label("选择工作区文件夹", systemImage: "folder.badge.plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(starters, id: \.self) { prompt in
                    Button {
                        composerText = prompt
                        send()
                    } label: {
                        Text(prompt)
                            .font(.system(size: 14))
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                            .padding(.horizontal, 16)
                            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.rCard))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: 660)
        .frame(maxWidth: .infinity)
        .padding(.top, 50)
        .padding(.horizontal, 24)
    }

    private var starters: [String] {
        thread.mode == .plan
        ? ["把目标拆解成任务", "起草一个冲刺计划", "找出风险与阻塞点", "为待办排定优先级"]
        : ["解释这个代码库", "查找并修复一个 Bug", "为某个模块补充单元测试", "重构一个文件让它更清晰"]
    }

    // MARK: Actions

    private func send() {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || !attachments.isEmpty), !thread.isStreaming else { return }
        let pending = attachments
        composerText = ""
        attachments = []
        appState.sendMessage(trimmed, attachments: pending, in: thread)
    }
}
