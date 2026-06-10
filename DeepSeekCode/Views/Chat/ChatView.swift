import SwiftUI
#if os(macOS)
import AppKit
#endif

struct ChatView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread

    @State private var composerText = ""
    @State private var attachments: [ComposerAttachment] = []
    /// When true, streamed output keeps the viewport pinned to the bottom.
    @State private var pinToBottom = true
    @State private var lastStreamScrollTime: Date = .distantPast

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                SessionHeaderView(thread: thread)
                messageList
                composer
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            trailingPanels
        }
        .background(Theme.appBackground)
        .background { rightToolShortcuts }
    }

    @ViewBuilder
    private var trailingPanels: some View {
        let showTitleBar = appState.isTitleBarRightPanelOpen
        let showRail = appState.showRightToolRail
        if showTitleBar || showRail {
            PanelDivider()
            RightToolRailResizeHandle()
            if showTitleBar {
                titleBarRightPanelContent
                    .frame(width: appState.rightToolRailWidth)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
            if showTitleBar && showRail {
                PanelDivider()
            }
            if showRail {
                RightToolRailView(thread: thread)
            }
        }
    }

    @ViewBuilder
    private var titleBarRightPanelContent: some View {
        if appState.showPlanMarkdownPanel {
            PlanMarkdownPanelView(thread: thread)
        } else if appState.showPlanPanel {
            TodoPanelView(thread: thread)
        }
    }

    /// Invisible shortcuts for the right tool rail cards.
    private var rightToolShortcuts: some View {
        Group {
            Button("") { appState.toggleRightTool(.files, in: thread) }
                .keyboardShortcut("p", modifiers: [.command])
            Button("") { appState.toggleRightTool(.browser, in: thread) }
                .keyboardShortcut("t", modifiers: [.command])
            Button("") { appState.toggleRightTool(.review, in: thread) }
                .keyboardShortcut("g", modifiers: [.control, .shift])
            Button("") { appState.toggleRightTool(.terminal, in: thread) }
                .keyboardShortcut("`", modifiers: [.control])
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
    }

    // Centered floating composer.
    private var composer: some View {
        ComposerView(
            thread: thread,
            text: $composerText,
            attachments: $attachments,
            onSend: send,
            onCancel: { appState.cancelStreaming(in: thread) },
            onSteer: { instruction in
                appState.steerThread(thread, instruction: instruction)
            }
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
                .trackScrollPinnedToBottom($pinToBottom)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.appBackground)
            // The timeline rebuilds its whole `turns` array on every streamed token.
            // Only follow the bottom while the user is already there so they can scroll
            // up freely during streaming.
            .onChange(of: thread.timelineRevision) {
                guard thread.isStreaming, pinToBottom else { return }
                let now = Date()
                guard now.timeIntervalSince(lastStreamScrollTime) >= 0.12 else { return }
                lastStreamScrollTime = now
                if let lastID = thread.turns.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                } else {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            // A new turn or message (e.g. on send): snap down once per turn.
            .onChange(of: thread.turns.count) {
                pinToBottom = true
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: thread.messages.count) {
                pinToBottom = true
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear {
                pinToBottom = true
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    // MARK: Empty state

    private var emptyState: some View {
        VStack(spacing: 22) {
            Group {
                if #available(macOS 15.0, *) {
                    Image(systemName: "apple.intelligence")
                } else {
                    Image(systemName: "sparkles")
                }
            }
            .font(.system(size: 28))
            .foregroundStyle(Theme.accent.opacity(0.8))

            Text(emptyStatePrompt)
                .font(.system(size: 30, weight: .semibold))
                .multilineTextAlignment(.center)

            ChatStarterGrid { prompt in
                composerText = prompt
                send()
            }
            .frame(maxWidth: 520)

            SessionUsageHeatmap()
                .frame(maxWidth: 520)
        }
        .frame(maxWidth: 660)
        .frame(maxWidth: .infinity, minHeight: 420)
        .padding(.horizontal, 24)
    }

    private var emptyStatePrompt: String {
        if let path = thread.workspacePath, !path.isEmpty {
            let name = appState.projectDisplayName(for: path)
            return "我们应该在 \(name) 中构建什么？"
        }
        return "我们应该构建什么？"
    }

    // MARK: Actions

    private func send() {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || !attachments.isEmpty), !thread.isStreaming else { return }
        let pending = attachments
        composerText = ""
        attachments = []
        pinToBottom = true
        appState.sendMessage(trimmed, attachments: pending, in: thread)
    }
}

// MARK: - Scroll pin tracking

private extension View {
    func trackScrollPinnedToBottom(_ pinned: Binding<Bool>, threshold: CGFloat = 72) -> some View {
        background {
            MacScrollPinObserver(isPinnedToBottom: pinned, threshold: threshold)
                .frame(width: 0, height: 0)
        }
    }
}

// MARK: - Right tool rail resize

private struct RightToolRailResizeHandle: View {
    @Environment(AppState.self) private var appState
    @State private var widthAtDragStart: CGFloat?
    @State private var hovering = false

    var body: some View {
        ZStack {
            Color.clear
            if hovering {
                PanelDivider()
            }
        }
        .frame(width: 5)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in
            hovering = inside
            if inside {
                NSCursor.resizeLeftRight.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    if widthAtDragStart == nil {
                        widthAtDragStart = appState.rightToolRailWidth
                    }
                    let proposed = (widthAtDragStart ?? appState.rightToolRailWidth) - value.translation.width
                    appState.setRightToolRailWidth(proposed, persistToDisk: false)
                }
                .onEnded { _ in
                    widthAtDragStart = nil
                    appState.persistRightToolRailWidth()
                }
        )
        .help("拖拽调节右侧面板宽度")
    }
}

#if os(macOS)
@MainActor
private final class ScrollPinCoordinator {
    var isPinnedToBottom: Binding<Bool> = .constant(false)
    var threshold: CGFloat = 72
    private let observer = ScrollBoundsObserver()

    func update(isPinnedToBottom: Binding<Bool>, threshold: CGFloat, hostView: NSView) {
        self.isPinnedToBottom = isPinnedToBottom
        self.threshold = threshold
        observer.attachIfNeeded(to: hostView, threshold: threshold, coordinator: self)
    }

    func reportPinned(_ pinned: Bool) {
        if isPinnedToBottom.wrappedValue != pinned {
            isPinnedToBottom.wrappedValue = pinned
        }
    }
}

/// Observes the enclosing `NSScrollView` clip view to detect whether the user is near the bottom.
private struct MacScrollPinObserver: NSViewRepresentable {
    @Binding var isPinnedToBottom: Bool
    var threshold: CGFloat

    func makeCoordinator() -> ScrollPinCoordinator { ScrollPinCoordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.update(isPinnedToBottom: $isPinnedToBottom, threshold: threshold, hostView: view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.update(isPinnedToBottom: $isPinnedToBottom, threshold: threshold, hostView: nsView)
    }
}

private final class ScrollBoundsObserver {
    private var token: NSObjectProtocol?
    private weak var scrollView: NSScrollView?
    private weak var coordinator: ScrollPinCoordinator?
    private var threshold: CGFloat = 72

    @MainActor
    func attachIfNeeded(to hostView: NSView, threshold: CGFloat, coordinator: ScrollPinCoordinator) {
        self.coordinator = coordinator
        self.threshold = threshold
        guard scrollView !== hostView.enclosingScrollView else {
            report()
            return
        }
        detach()
        guard let scrollView = hostView.enclosingScrollView else { return }
        self.scrollView = scrollView
        scrollView.contentView.postsBoundsChangedNotifications = true
        token = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            self?.report()
        }
        report()
    }

    private func detach() {
        if let token { NotificationCenter.default.removeObserver(token) }
        token = nil
        scrollView = nil
        coordinator = nil
    }

    private func report() {
        guard let scrollView, let documentView = scrollView.documentView else { return }
        let clip = scrollView.contentView
        let visibleBottom = clip.bounds.origin.y + clip.bounds.height
        let contentHeight = documentView.bounds.height
        let pinned = (contentHeight - visibleBottom) <= threshold
        Task { @MainActor [weak coordinator] in
            coordinator?.reportPinned(pinned)
        }
    }

    deinit { detach() }
}
#endif
