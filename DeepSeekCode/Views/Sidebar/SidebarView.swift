import SwiftUI

struct SidebarView: View {
    @Environment(AppState.self) private var appState
    @State private var renamingThread: ChatThread?
    @State private var renameText = ""
    @State private var projectsCollapsed = false
    @State private var collapsedProjects: Set<String> = []
    @State private var renamingProjectPath: String?
    @State private var projectRenameText = ""
    private var sidebarThreads: [ChatThread] {
        appState.threads.filter { !appState.isWeixinThread($0) }
    }

    private var pinnedThreads: [ChatThread] {
        appState.pinnedThreads(from: sidebarThreads)
    }

    private var projectGroups: [(path: String, name: String, threads: [ChatThread])] {
        appState.allProjectPaths.map { path -> (path: String, name: String, threads: [ChatThread]) in
            let ts = sidebarThreads.filter { $0.workspacePath == path && !appState.isPinned($0) }
            return (path: path, name: appState.projectDisplayName(for: path), threads: ts)
        }
    }

    private var looseThreads: [ChatThread] {
        sidebarThreads.filter { thread in
            guard !appState.isPinned(thread) else { return false }
            guard let path = thread.workspacePath, !path.isEmpty else { return true }
            return appState.isProjectHidden(path)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            sidebarChrome
            topNav

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if !pinnedThreads.isEmpty {
                        SidebarSectionHeader(title: "置顶")
                        ForEach(pinnedThreads) { thread in
                            threadRow(thread)
                                .padding(.horizontal, Theme.sidebarRowInset)
                        }
                    }

                    projectsHeader

                    if !projectsCollapsed {
                        ForEach(projectGroups, id: \.path) { group in
                            ProjectGroupView(
                                path: group.path,
                                name: group.name,
                                threads: group.threads,
                                isCollapsed: collapsedProjects.contains(group.path),
                                isRenaming: renamingProjectPath == group.path,
                                projectRenameText: $projectRenameText,
                                selectedThreadId: appState.selectedThreadId,
                                renamingThread: $renamingThread,
                                renameText: $renameText,
                                onToggle: { toggleProject(group.path) },
                                onNewThread: { appState.newThreadInProject(group.path) },
                                onSelect: { appState.selectThread($0.id) },
                                onCommitRename: { thread in
                                    if !renameText.isEmpty { thread.title = renameText; appState.persist() }
                                    renamingThread = nil
                                },
                                onRename: { thread in renamingThread = thread; renameText = thread.title },
                                onDelete: { thread in appState.deleteThread(thread) },
                                onRenameProject: {
                                    renamingProjectPath = group.path
                                    projectRenameText = group.name
                                },
                                onCommitProjectRename: {
                                    appState.setProjectLabel(projectRenameText, for: group.path)
                                    renamingProjectPath = nil
                                },
                                onRemoveProject: { appState.removeProject(group.path) }
                            )
                        }
                    }

                    if !looseThreads.isEmpty {
                        SidebarSectionHeader(title: "对话")
                        ForEach(looseThreads) { thread in
                            threadRow(thread)
                                .padding(.horizontal, Theme.sidebarRowInset)
                        }
                    }
                }
                .padding(.bottom, 8)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.sidebarBackground)

            bottomBar
        }
        .frame(maxHeight: .infinity)
        .background(Theme.sidebarBackground)
        .ignoresSafeArea(.container, edges: .top)
    }

    private func toggleProject(_ path: String) {
        if collapsedProjects.contains(path) { collapsedProjects.remove(path) }
        else { collapsedProjects.insert(path) }
    }

    private func threadRow(_ thread: ChatThread) -> some View {
        ThreadRow(
            thread: thread,
            isSelected: appState.selectedThreadId == thread.id,
            isPinned: appState.isPinned(thread),
            isRenaming: renamingThread?.id == thread.id,
            renameText: $renameText,
            onSelect: { appState.selectThread(thread.id) },
            onCommitRename: {
                if !renameText.isEmpty { thread.title = renameText; appState.persist() }
                renamingThread = nil
            },
            onRename: { renamingThread = thread; renameText = thread.title },
            onTogglePin: { appState.togglePinThread(thread) },
            onDelete: { appState.deleteThread(thread) }
        )
    }

    private var sidebarChrome: some View {
        HStack(spacing: 8) {
            TrafficLightButtons()
                .padding(.leading, 12)
            Spacer(minLength: 0)
            WindowNavigationControls(useSidebarChromeStyle: true)
                .padding(.trailing, 12)
        }
        .frame(height: Theme.titleBarHeight)
        .background(Theme.sidebarBackground)
    }

    private var topNav: some View {
        VStack(alignment: .leading, spacing: 4) {
            SidebarNavRow(title: "新对话", systemImage: "square.and.pencil") {
                appState.newThread(mode: .code)
            }
            SidebarNavRow(title: "搜索", systemImage: "magnifyingglass", isSelected: appState.showConversationSearch) {
                appState.openConversationSearch()
            }
            SidebarNavRow(title: "插件", systemImage: "square.grid.2x2", isSelected: appState.showPluginsPanel) {
                withAnimation(.easeOut(duration: 0.18)) { appState.openPluginsPanel() }
            }
            SidebarNavRow(title: "自动化", systemImage: "clock", isSelected: appState.showAutomationPanel) {
                withAnimation(.easeOut(duration: 0.18)) { appState.openAutomationPanel() }
            }
            SidebarNavRow(title: "连接手机", systemImage: "iphone", isSelected: appState.showPhoneConnectionPanel, iconAccent: Theme.mobileAccent) {
                withAnimation(.easeOut(duration: 0.18)) { appState.openPhoneConnectionPanel() }
            }
        }
        .padding(.horizontal, Theme.sidebarRowInset)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var bottomBar: some View {
        SidebarNavRow(
            title: "设置",
            systemImage: "gearshape",
            isSelected: appState.showSettingsPanel
        ) {
            withAnimation(.easeOut(duration: 0.18)) { appState.openSettingsPanel() }
        }
        .padding(.horizontal, Theme.sidebarRowInset)
        .padding(.vertical, 12)
    }

    // MARK: Projects header

    private var projectsHeader: some View {
        HStack(spacing: 2) {
            Text("项目")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)

            HeaderIconButton(
                systemName: projectsCollapsed ? "chevron.right" : "chevron.down",
                help: projectsCollapsed ? "展开项目" : "折叠项目"
            ) {
                withAnimation(.easeOut(duration: 0.15)) { projectsCollapsed.toggle() }
            }

            Menu {
                Button("折叠全部项目") {
                    withAnimation(.easeOut(duration: 0.15)) {
                        collapsedProjects = Set(appState.allProjectPaths)
                    }
                }
                Button("展开全部项目") {
                    withAnimation(.easeOut(duration: 0.15)) {
                        collapsedProjects.removeAll()
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .help("项目选项")

            HeaderIconButton(systemName: "folder.badge.plus", help: "添加项目") {
                appState.addProject()
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }

}

// MARK: - Nav row (Cursor / Codex style: icon + label, single column)

private struct SidebarNavRow: View {
    let title: String
    let systemImage: String
    var isSelected: Bool = false
    var iconAccent: Color? = nil
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 14, weight: .regular))
                    .frame(width: 18)
                    .foregroundStyle(iconAccent ?? Color.secondary)
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 30)
            .padding(.horizontal, Theme.sidebarRowContentPadding)
            .background(backgroundFill, in: RoundedRectangle(cornerRadius: Theme.rSelected, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var backgroundFill: Color {
        if isSelected { return Theme.sidebarRowSelected }
        if hovering { return Theme.sidebarRowHover }
        return .clear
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
                    hovering ? Theme.sidebarRowHover : .clear,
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
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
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
    let isRenaming: Bool
    @Binding var projectRenameText: String
    let selectedThreadId: UUID?
    @Binding var renamingThread: ChatThread?
    @Binding var renameText: String
    var onToggle: () -> Void
    var onNewThread: () -> Void
    var onSelect: (ChatThread) -> Void
    var onCommitRename: (ChatThread) -> Void
    var onRename: (ChatThread) -> Void
    var onDelete: (ChatThread) -> Void
    var onRenameProject: () -> Void
    var onCommitProjectRename: () -> Void
    var onRemoveProject: () -> Void
    @Environment(AppState.self) private var appState
    @State private var hovering = false

    private var containsSelectedThread: Bool {
        guard let selectedThreadId else { return false }
        return threads.contains { $0.id == selectedThreadId }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(action: onToggle) {
                HStack(spacing: 10) {
                    Image(systemName: "folder")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .frame(width: 17)
                    if isRenaming {
                        TextField("项目名称", text: $projectRenameText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 14, weight: .medium))
                            .onSubmit { onCommitProjectRename() }
                    } else {
                        Text(name)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(containsSelectedThread ? Color.primary : Color.primary.opacity(0.85))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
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
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 28)
                .padding(.horizontal, Theme.sidebarRowContentPadding)
                .background(projectRowBackground, in: RoundedRectangle(cornerRadius: Theme.rSelected, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.sidebarRowInset)
            .onHover { hovering = $0 }
            .contextMenu {
                Button { onNewThread() } label: { Label("新建对话", systemImage: "square.and.pencil") }
                Button { onRenameProject() } label: { Label("重命名", systemImage: "pencil") }
                Divider()
                Button(role: .destructive) { onRemoveProject() } label: { Label("移除项目", systemImage: "trash") }
            }

            if !isCollapsed {
                if threads.isEmpty {
                    Text("暂无对话")
                        .font(.system(size: 13))
                        .foregroundStyle(.tertiary)
                        .padding(.leading, 60)
                        .padding(.vertical, 4)
                } else {
                    ForEach(threads) { thread in
                        ThreadRow(
                            thread: thread,
                            isSelected: selectedThreadId == thread.id,
                            isPinned: appState.isPinned(thread),
                            isRenaming: renamingThread?.id == thread.id,
                            renameText: $renameText,
                            leadingInset: Theme.sidebarThreadNestInset,
                            onSelect: { onSelect(thread) },
                            onCommitRename: { onCommitRename(thread) },
                            onRename: { onRename(thread) },
                            onTogglePin: { appState.togglePinThread(thread) },
                            onDelete: { onDelete(thread) }
                        )
                        .padding(.horizontal, Theme.sidebarRowInset)
                    }
                }
            }
        }
        .padding(.bottom, 4)
    }

    private var projectRowBackground: Color {
        if containsSelectedThread { return Theme.sidebarRowSelected }
        if hovering { return Theme.sidebarRowHover }
        return .clear
    }
}

// MARK: - Thread row

private struct ThreadRow: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    let isSelected: Bool
    let isPinned: Bool
    let isRenaming: Bool
    @Binding var renameText: String
    var leadingInset: CGFloat = 0
    var onSelect: () -> Void
    var onCommitRename: () -> Void
    var onRename: () -> Void
    var onTogglePin: () -> Void
    var onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 10) {
                if leadingInset > 0 {
                    Color.clear.frame(width: leadingInset)
                }
                if isRenaming {
                    TextField("名称", text: $renameText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14, weight: .medium))
                        .onSubmit { onCommitRename() }
                } else {
                    Text(thread.title)
                        .lineLimit(1)
                        .font(.system(size: 14, weight: isSelected ? .medium : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                }

                Spacer(minLength: 8)

                if thread.hasUnread {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6)
                } else if thread.isStreaming {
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 28)
            .padding(.horizontal, Theme.sidebarRowContentPadding)
            .background(rowBackground, in: RoundedRectangle(cornerRadius: Theme.rSelected, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button(isPinned ? "取消置顶" : "置顶", action: onTogglePin)
            Button("重命名", action: onRename)
            Button("分叉", systemImage: "arrow.triangle.branch") {
                appState.forkThread(thread)
            }
            if thread.isStreaming {
                Button("中断", systemImage: "stop.fill") {
                    appState.interruptThread(thread)
                }
            }
            Button("归档", systemImage: "archivebox") {
                appState.archiveThread(thread)
            }
            Divider()
            Button("删除", role: .destructive, action: onDelete)
        }
    }

    private var rowBackground: Color {
        if isSelected { return Theme.sidebarRowSelected }
        if hovering { return Theme.sidebarRowHover }
        return .clear
    }

    /// Compact, Codex-style relative time: 刚刚 / 5 分 / 8 小时 / 2 周 …
    private func shortRelative(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) 分" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) 小时" }
        let days = hours / 24
        if days < 7 { return "\(days) 天" }
        let weeks = days / 7
        if weeks < 5 { return "\(weeks) 周" }
        let months = days / 30
        if months < 12 { return "\(months) 个月" }
        return "\(days / 365) 年"
    }
}
