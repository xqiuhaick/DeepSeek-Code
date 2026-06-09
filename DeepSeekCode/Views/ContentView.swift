import SwiftUI
import AppKit

struct ContentView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        @Bindable var appState = appState

        Group {
            if appState.showSettingsPanel {
                // Settings take over the whole window (its own sidebar sits directly
                // under the traffic lights), replacing the chat split view entirely.
                SettingsView()
            } else if appState.showPluginsPanel {
                // Plugins management takes over the whole window, same as Settings.
                PluginsView()
            } else {
                // Custom HStack layout — same structure as SettingsView — so the only
                // sidebar control is our toolbar button. (NavigationSplitView used to
                // auto-inject a second, system-style sidebar toggle.)
                HStack(spacing: 0) {
                    if appState.showSidebar {
                        SidebarView()
                            .frame(width: 300)
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    Group {
                        if let thread = appState.selectedThread {
                            ChatView(thread: thread)
                                .id(thread.id)
                        } else {
                            WelcomeView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.appBackground)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                ToolbarIconButton(systemImage: "sidebar.leading", help: "侧边栏") {
                    toggleSidebar()
                }
            }
        }
        .animation(.easeOut(duration: 0.18), value: appState.showSettingsPanel)
    }

    private func toggleSidebar() {
        withAnimation(.easeOut(duration: 0.18)) {
            appState.showSidebar.toggle()
        }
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
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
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
