import SwiftUI
import AppKit

@MainActor
private final class ConversationSearchKeyMonitor {
    private var monitor: Any?
    private var onUp: () -> Void = {}
    private var onDown: () -> Void = {}
    private var onConfirm: () -> Void = {}
    private var onDismiss: () -> Void = {}
    private var onShortcut: (Int) -> Void = { _ in }

    func configure(
        onUp: @escaping () -> Void,
        onDown: @escaping () -> Void,
        onConfirm: @escaping () -> Void,
        onDismiss: @escaping () -> Void,
        onShortcut: @escaping (Int) -> Void
    ) {
        self.onUp = onUp
        self.onDown = onDown
        self.onConfirm = onConfirm
        self.onDismiss = onDismiss
        self.onShortcut = onShortcut
    }

    func install() {
        remove()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            switch event.keyCode {
            case 126:
                Task { @MainActor in self.onUp() }
                return nil
            case 125:
                Task { @MainActor in self.onDown() }
                return nil
            case 36, 76:
                Task { @MainActor in self.onConfirm() }
                return nil
            case 53:
                Task { @MainActor in self.onDismiss() }
                return nil
            default:
                if event.modifierFlags.contains(.command),
                   let digit = Int(event.charactersIgnoringModifiers ?? ""),
                   (1...9).contains(digit) {
                    Task { @MainActor in self.onShortcut(digit) }
                    return nil
                }
                return event
            }
        }
    }

    func remove() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }
}

// MARK: - Centered conversation search (Codex-style quick switcher)

struct ConversationSearchOverlay: View {
    @Environment(AppState.self) private var appState
    @State private var query = ""
    @State private var selectedIndex = 0
    @FocusState private var searchFocused: Bool
    @State private var keyMonitor = ConversationSearchKeyMonitor()

    private struct Row: Identifiable {
        let id: UUID
        let thread: ChatThread
        let shortcut: Int?
    }

    private var searchableThreads: [ChatThread] {
        appState.threads.filter { !appState.isWeixinThread($0) && !$0.isArchived }
    }

    private var filteredThreads: [ChatThread] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return searchableThreads.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }

    private var pinnedRows: [Row] {
        let pinned = appState.pinnedThreads(from: searchableThreads)
        let source = query.isEmpty ? pinned : filteredThreads.filter { appState.isPinned($0) }
        return assignShortcuts(to: source)
    }

    private var recentRows: [Row] {
        guard query.isEmpty else {
            return assignShortcuts(to: filteredThreads.filter { !appState.isPinned($0) }, startingAt: 1)
        }
        let recent = searchableThreads
            .filter { !appState.isPinned($0) }
            .sorted { $0.createdAt > $1.createdAt }
            .prefix(20)
        return assignShortcuts(to: Array(recent), startingAt: pinnedRows.count + 1)
    }

    private var flatRows: [Row] {
        if query.isEmpty {
            return pinnedRows + recentRows
        }
        return assignShortcuts(to: filteredThreads)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 0) {
                searchField
                Divider()
                resultsList
            }
            .frame(width: 520)
            .frame(maxHeight: min(520, (NSScreen.main?.visibleFrame.height ?? 800) * 0.65))
            .background(Theme.elevatedBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 32, x: 0, y: 16)
            .onAppear {
                query = ""
                selectedIndex = 0
                searchFocused = true
                syncKeyMonitor()
                keyMonitor.install()
            }
            .onDisappear {
                keyMonitor.remove()
            }
            .onChange(of: query) { _, _ in
                selectedIndex = 0
                syncKeyMonitor()
            }
            .onChange(of: selectedIndex) { _, _ in syncKeyMonitor() }
            .onChange(of: flatRows.count) { _, count in
                if selectedIndex >= count {
                    selectedIndex = max(0, count - 1)
                }
                syncKeyMonitor()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("搜索对话", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 16))
                .focused($searchFocused)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .layoutPriority(1)
    }

    private var resultsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if query.isEmpty {
                        if !pinnedRows.isEmpty {
                            sectionHeader("置顶对话")
                            ForEach(Array(pinnedRows.enumerated()), id: \.element.id) { index, row in
                                rowButton(row, globalIndex: index)
                            }
                        }
                        if !recentRows.isEmpty {
                            sectionHeader("近期对话")
                            ForEach(Array(recentRows.enumerated()), id: \.element.id) { offset, row in
                                rowButton(row, globalIndex: pinnedRows.count + offset)
                            }
                        }
                    } else if flatRows.isEmpty {
                        Text("无匹配对话")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 20)
                    } else {
                        sectionHeader("搜索结果")
                        ForEach(Array(flatRows.enumerated()), id: \.element.id) { index, row in
                            rowButton(row, globalIndex: index)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(maxHeight: 440)
            .onChange(of: selectedIndex) { _, index in
                guard flatRows.indices.contains(index) else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(flatRows[index].id, anchor: .center)
                }
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 4)
    }

    private func rowButton(_ row: Row, globalIndex: Int) -> some View {
        let selected = globalIndex == selectedIndex
        return Button {
            select(row.thread)
        } label: {
            HStack(spacing: 10) {
                Text(row.thread.title)
                    .font(.system(size: 14, weight: selected ? .medium : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if let path = row.thread.workspacePath, !path.isEmpty {
                    Text(appState.projectDisplayName(for: path))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: 120, alignment: .trailing)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.subtleFill, in: Capsule())
                }

                if let shortcut = row.shortcut, query.isEmpty {
                    Text("⌘\(shortcut)")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .frame(width: 28, alignment: .trailing)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(
                selected ? Theme.subtleFill : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .id(row.id)
    }

    private func assignShortcuts(to threads: [ChatThread], startingAt: Int = 1) -> [Row] {
        var next = startingAt
        return threads.map { thread in
            let shortcut = next <= 9 ? next : nil
            if next <= 9 { next += 1 }
            return Row(id: thread.id, thread: thread, shortcut: shortcut)
        }
    }

    private func moveSelection(by delta: Int) {
        guard !flatRows.isEmpty else { return }
        selectedIndex = (selectedIndex + delta + flatRows.count) % flatRows.count
    }

    private func confirmSelection() {
        guard flatRows.indices.contains(selectedIndex) else { return }
        select(flatRows[selectedIndex].thread)
    }

    private func select(_ thread: ChatThread) {
        appState.selectThread(thread.id)
        dismiss()
    }

    private func dismiss() {
        appState.showConversationSearch = false
    }

    private func syncKeyMonitor() {
        let rows = flatRows
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        keyMonitor.configure(
            onUp: { moveSelection(by: -1) },
            onDown: { moveSelection(by: 1) },
            onConfirm: { confirmSelection() },
            onDismiss: { dismiss() },
            onShortcut: { digit in
                guard trimmedQuery.isEmpty,
                      let row = rows.first(where: { $0.shortcut == digit }) else { return }
                select(row.thread)
            }
        )
    }
}
