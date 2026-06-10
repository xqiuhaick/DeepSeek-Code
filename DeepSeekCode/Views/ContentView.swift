import SwiftUI
import AppKit

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState

        HStack(spacing: 0) {
            if appState.showSidebar {
                SidebarView()
                    .frame(width: appState.sidebarWidth)
                    .background(Theme.sidebarBackground)

                PanelDivider()
                SidebarResizeHandle()
            }

            ZStack {
                VStack(spacing: 0) {
                    WindowTitleBar()
                    detailContent
                }
                if appState.showSettingsPanel {
                    SettingsView()
                        .transition(.opacity)
                        .zIndex(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.appBackground)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WindowChromeConfigurator())
        .ignoresSafeArea(.container, edges: .top)
        .toolbar(.hidden, for: .windowToolbar)
        .overlay {
            if appState.showConversationSearch {
                ConversationSearchOverlay()
                    .transition(.opacity)
                    .zIndex(100)
            }
        }
        .animation(.easeOut(duration: 0.18), value: appState.showConversationSearch)
        .animation(.easeOut(duration: 0.18), value: appState.showSettingsPanel)
        .animation(.easeOut(duration: 0.18), value: appState.showPluginsPanel)
        .animation(.easeOut(duration: 0.18), value: appState.showAutomationPanel)
        .animation(.easeOut(duration: 0.18), value: appState.showPhoneConnectionPanel)
        .animation(.easeOut(duration: 0.18), value: appState.showSidebar)
    }

    @ViewBuilder
    private var detailContent: some View {
        if appState.showPluginsPanel {
            PluginsView()
        } else if appState.showAutomationPanel {
            ScheduleView()
        } else if appState.showPhoneConnectionPanel {
            PhoneConnectionPanelView()
        } else if let thread = appState.selectedThread {
            ChatView(thread: thread)
                .id(thread.id)
        } else {
            WelcomeView()
        }
    }
}

// MARK: - Sidebar resize

private struct SidebarResizeHandle: View {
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
                            widthAtDragStart = appState.sidebarWidth
                        }
                        let proposed = (widthAtDragStart ?? appState.sidebarWidth) + value.translation.width
                        appState.setSidebarWidth(proposed, persistToDisk: false)
                    }
                    .onEnded { _ in
                        widthAtDragStart = nil
                        appState.persistSidebarWidth()
                    }
            )
            .help("拖拽调节侧栏宽度")
    }
}

// MARK: - Workspace toolbar menu

struct WorkspaceToolbarMenu: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread

    var body: some View {
        Menu {
            Button {
                if let path = WorkspaceAccess.pickFolder() { appState.setWorkspace(path, for: thread) }
            } label: { Label("选择工作区…", systemImage: "folder.badge.plus") }
            if thread.workspacePath != nil {
                Button(role: .destructive) { appState.setWorkspace(nil, for: thread) } label: {
                    Label("清除工作区", systemImage: "xmark")
                }
            }
            Divider()
            Picker("权限", selection: Binding(
                get: { appState.agentSettings.permissionMode },
                set: { appState.agentSettings.permissionMode = $0 })) {
                ForEach(PermissionMode.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "folder")
                Text(WorkspaceAccess.label(for: thread.workspacePath))
                    .lineLimit(1)
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("工作区与权限")
    }
}

// MARK: - Welcome (no thread)

struct WelcomeView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "sparkles")
                .font(.system(size: 30))
                .foregroundStyle(Theme.accent.opacity(0.85))
            VStack(spacing: 6) {
                Text("DeepSeek Code")
                    .font(.system(size: 28, weight: .semibold))
                Text("选择一个对话，或开始新对话")
                    .foregroundStyle(.secondary)
            }
            Button { appState.newThread(mode: .code) } label: {
                Label("新对话", systemImage: "plus.bubble")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.approvalPrimaryLabel)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("n", modifiers: [.command])
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
