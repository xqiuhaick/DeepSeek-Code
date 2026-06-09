import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @State private var searchText = ""
    @State private var showSearch = false
    @State private var renamingThread: ChatThread?
    @State private var renameText = ""
    @State private var showingSchedule = false
    @State private var showingPhoneConnection = false
    @State private var projectsCollapsed = false
    @State private var collapsedProjects: Set<String> = []
    @FocusState private var searchFocused: Bool

    private var filteredThreads: [ChatThread] {
        guard !searchText.isEmpty else { return appState.threads }
        return appState.threads.filter { $0.title.localizedCaseInsensitiveContains(searchText) }
    }

    private var projectGroups: [(path: String, name: String, threads: [ChatThread])] {
        let groups = appState.allProjectPaths.map { path -> (path: String, name: String, threads: [ChatThread]) in
            let ts = filteredThreads.filter { $0.workspacePath == path }
            return (path: path, name: WorkspaceAccess.label(for: path), threads: ts)
        }
        // While searching, hide projects that have no matching conversations.
        return searchText.isEmpty ? groups : groups.filter { !$0.threads.isEmpty }
    }

    private var looseThreads: [ChatThread] {
        filteredThreads.filter { $0.workspacePath == nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            if showSearch {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    TextField("搜索对话", text: $searchText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($searchFocused)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                .padding(.horizontal, 12)
                .padding(.top, 6)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    projectsHeader

                    if !projectsCollapsed {
                        ForEach(projectGroups, id: \.path) { group in
                            ProjectGroupView(
                                path: group.path,
                                name: group.name,
                                threads: group.threads,
                                isCollapsed: collapsedProjects.contains(group.path),
                                selectedThreadId: appState.selectedThreadId,
                                renamingThread: $renamingThread,
                                renameText: $renameText,
                                onToggle: { toggleProject(group.path) },
                                onNewThread: { appState.newThreadInProject(group.path) },
                                onSelect: {
                                    appState.showSettingsPanel = false
                                    appState.showPluginsPanel = false
                                    appState.selectedThreadId = $0.id
                                },
                                onCommitRename: { thread in
                                    if !renameText.isEmpty { thread.title = renameText; appState.persist() }
                                    renamingThread = nil
                                },
                                onRename: { thread in renamingThread = thread; renameText = thread.title },
                                onDelete: { thread in appState.deleteThread(thread) },
                                onRemoveProject: { appState.removeProject(group.path) }
                            )
                        }
                    }

                    if !looseThreads.isEmpty {
                        SidebarSectionHeader(title: "对话")
                        ForEach(looseThreads) { thread in
                            ThreadRow(
                                thread: thread,
                                isSelected: appState.selectedThreadId == thread.id,
                                isRenaming: renamingThread?.id == thread.id,
                                renameText: $renameText,
                                onSelect: {
                                    appState.showSettingsPanel = false
                                    appState.showPluginsPanel = false
                                    appState.selectedThreadId = thread.id
                                },
                                onCommitRename: {
                                    if !renameText.isEmpty { thread.title = renameText; appState.persist() }
                                    renamingThread = nil
                                },
                                onRename: { renamingThread = thread; renameText = thread.title },
                                onDelete: { appState.deleteThread(thread) }
                            )
                            .padding(.horizontal, 10)
                        }
                    }
                }
                .padding(.bottom, 8)
            }
            .scrollContentBackground(.hidden)

            bottomBar
        }
        .background(sidebarBackground)
        .navigationTitle("")
        .navigationSplitViewColumnWidth(300)
        .sheet(isPresented: $showingSchedule) { ScheduleView() }
        .sheet(isPresented: $showingPhoneConnection) { PhoneConnectionSheet() }
    }

    private func toggleProject(_ path: String) {
        if collapsedProjects.contains(path) { collapsedProjects.remove(path) }
        else { collapsedProjects.insert(path) }
    }

    private var topBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The unified toolbar already reserves the traffic-light row, so we
            // only need a small top inset before the nav buttons.
            Spacer().frame(height: 14)

            VStack(spacing: 2) {
                SidebarNavButton(title: "新对话", systemImage: "square.and.pencil") {
                    appState.showSettingsPanel = false
                    appState.showPluginsPanel = false
                    appState.newThread(mode: .code)
                }
                SidebarNavButton(title: "搜索", systemImage: "magnifyingglass") {
                    appState.showSettingsPanel = false
                    appState.showPluginsPanel = false
                    withAnimation(.easeOut(duration: 0.15)) { showSearch.toggle() }
                    if showSearch { searchFocused = true } else { searchText = "" }
                }
                SidebarNavButton(title: "自动化", systemImage: "clock") {
                    appState.showSettingsPanel = false
                    appState.showPluginsPanel = false
                    showingSchedule = true
                }
                SidebarNavButton(title: "插件", systemImage: "puzzlepiece.extension",
                                 isSelected: appState.showPluginsPanel) {
                    appState.showSettingsPanel = false
                    withAnimation(.easeOut(duration: 0.18)) { appState.showPluginsPanel = true }
                }
                SidebarNavButton(title: "连接手机", systemImage: "iphone") {
                    appState.showSettingsPanel = false
                    appState.showPluginsPanel = false
                    showingPhoneConnection = true
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
        }
    }

    // MARK: Projects header

    private var projectsHeader: some View {
        HStack(spacing: 2) {
            Text("项目")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.tertiary)
            Spacer(minLength: 0)

            HeaderIconButton(
                systemName: projectsCollapsed ? "chevron.right" : "chevron.down",
                help: projectsCollapsed ? "展开项目" : "折叠项目"
            ) {
                withAnimation(.easeOut(duration: 0.15)) { projectsCollapsed.toggle() }
            }

            HeaderIconButton(systemName: "folder.badge.plus", help: "添加项目") {
                appState.addProject()
            }
        }
        .padding(.horizontal, 30)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

    private var bottomBar: some View {
        VStack(spacing: 8) {
            SidebarNavButton(
                title: "设置",
                systemImage: "gearshape",
                isSelected: appState.showSettingsPanel
            ) {
                withAnimation(.easeOut(duration: 0.18)) {
                    appState.showSettingsPanel = true
                    appState.showPluginsPanel = false
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }

    private var sidebarBackground: some View {
        Rectangle()
            .fill(Color(nsColor: .controlBackgroundColor))
            .overlay(alignment: .trailing) {
                Divider().opacity(0.45)
            }
    }
}

// MARK: - Header icon button

private struct HeaderIconButton: View {
    let systemName: String
    let help: String
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 20)
                .background(
                    hovering ? Color.primary.opacity(0.08) : .clear,
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

// MARK: - Section header

private struct SidebarSectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 30)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }
}

// MARK: - Project group

private struct ProjectGroupView: View {
    let path: String
    let name: String
    let threads: [ChatThread]
    let isCollapsed: Bool
    let selectedThreadId: UUID?
    @Binding var renamingThread: ChatThread?
    @Binding var renameText: String
    var onToggle: () -> Void
    var onNewThread: () -> Void
    var onSelect: (ChatThread) -> Void
    var onCommitRename: (ChatThread) -> Void
    var onRename: (ChatThread) -> Void
    var onDelete: (ChatThread) -> Void
    var onRemoveProject: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 17)
                    Text(name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    // Always laid out (space reserved) so hover doesn't reflow the row.
                    Button(action: onNewThread) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("在此项目内新建对话")
                    .opacity(hovering ? 1 : 0)
                    .allowsHitTesting(hovering)
                }
                .frame(height: 20)
                .padding(.leading, 30)
                .padding(.trailing, 18)
                .padding(.vertical, 3)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .contextMenu {
                Button { onNewThread() } label: { Label("新建对话", systemImage: "square.and.pencil") }
                Divider()
                Button(role: .destructive) { onRemoveProject() } label: { Label("移除项目", systemImage: "trash") }
            }

            if !isCollapsed {
                if threads.isEmpty {
                    Text("暂无对话")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 60)
                        .padding(.vertical, 3)
                } else {
                    ForEach(threads) { thread in
                        ThreadRow(
                            thread: thread,
                            isSelected: selectedThreadId == thread.id,
                            isRenaming: renamingThread?.id == thread.id,
                            renameText: $renameText,
                            onSelect: { onSelect(thread) },
                            onCommitRename: { onCommitRename(thread) },
                            onRename: { onRename(thread) },
                            onDelete: { onDelete(thread) }
                        )
                        .padding(.leading, 46)
                        .padding(.trailing, 14)
                    }
                }
            }
        }
        .padding(.bottom, 2)
    }
}

// MARK: - Nav components

struct SidebarNavLabel: View {
    let title: String
    let systemImage: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .regular))
                .frame(width: 20)
                .foregroundStyle(.secondary)
            Text(title).font(.system(size: 14, weight: .semibold))
            Spacer()
        }
        .foregroundStyle(.primary)
        .frame(height: 24)
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

struct SidebarNavButton: View {
    let title: String
    let systemImage: String
    var isSelected: Bool = false
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            SidebarNavLabel(title: title, systemImage: systemImage)
                .background(backgroundFill, in: RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var backgroundFill: Color {
        if isSelected { return Theme.selectionFill }
        if hovering { return Theme.hoverFill }
        return .clear
    }
}

// MARK: - Thread row

private struct ThreadRow: View {
    @Bindable var thread: ChatThread
    let isSelected: Bool
    let isRenaming: Bool
    @Binding var renameText: String
    var onSelect: () -> Void
    var onCommitRename: () -> Void
    var onRename: () -> Void
    var onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                if isRenaming {
                    TextField("名称", text: $renameText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, weight: .medium))
                        .onSubmit { onCommitRename() }
                } else {
                    Text(thread.title)
                        .lineLimit(1)
                        .font(.system(size: 14, weight: .medium))
                }

                Spacer(minLength: 6)

                if thread.isStreaming {
                    HStack(spacing: 4) {
                        DotBadge(color: Theme.running)
                        Text("live")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.tertiary)
                    }
                } else {
                    Text(shortRelative(thread.createdAt))
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .frame(height: 20)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(rowBackground, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("重命名", action: onRename)
            Divider()
            Button("删除", role: .destructive, action: onDelete)
        }
    }

    private var rowBackground: Color {
        if isSelected { return Theme.selectionFill }
        if hovering { return Theme.hoverFill }
        return .clear
    }

    /// Compact, Codex-style relative time: 刚刚 / 5分 / 8小时 / 2周 / 3个月 / 1年.
    private func shortRelative(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes)分" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours)小时" }
        let days = hours / 24
        if days < 7 { return "\(days)天" }
        let weeks = days / 7
        if weeks < 5 { return "\(weeks)周" }
        let months = days / 30
        if months < 12 { return "\(months)个月" }
        return "\(days / 365)年"
    }
}
