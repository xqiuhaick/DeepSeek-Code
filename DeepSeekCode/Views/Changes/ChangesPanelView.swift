import SwiftUI

// MARK: - Change-review panel ("本轮变更")
// Right-hand panel that aggregates every file the agent has written/edited, grouped
// by file with a net diff, and lets the user accept, undo, or open each one.

/// A file's net change, aggregating multiple operations on the same path within scope.
private struct FileChangeGroup: Identifiable {
    var id: String { absolutePath }
    let absolutePath: String
    let path: String
    let kind: FileChangeKind
    let additions: Int
    let deletions: Int
    let netDiff: String
    let timestamp: Date
    let pending: Bool
    let accepted: Bool
}

struct ChangesPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    var embeddedInRail: Bool = false
    var externalScope: Binding<Scope>? = nil

    enum Scope: String, CaseIterable, Identifiable {
        case thisTurn = "本轮"
        case all = "全部"
        var id: String { rawValue }
        var embeddedLabel: String {
            switch self {
            case .thisTurn: return "上轮对话"
            case .all: return "全部"
            }
        }
    }

    struct Metrics {
        var additions: Int
        var deletions: Int
        var hasPending: Bool
    }

    static func metrics(for thread: ChatThread, scope: Scope) -> Metrics {
        let groups = buildGroups(thread: thread, scope: scope)
        return Metrics(
            additions: groups.reduce(0) { $0 + $1.additions },
            deletions: groups.reduce(0) { $0 + $1.deletions },
            hasPending: groups.contains { $0.pending }
        )
    }

    @State private var internalScope: Scope = .all
    @State private var cachedGroups: [FileChangeGroup] = []
    @State private var selectedPath: String?
    @State private var filter = ""

    private var lastTurnID: UUID? { thread.turns.last?.id }

    private var scope: Binding<Scope> {
        externalScope ?? $internalScope
    }

    private func rebuildGroups() -> [FileChangeGroup] {
        Self.buildGroups(thread: thread, scope: scope.wrappedValue)
    }

    private static func buildGroups(thread: ChatThread, scope: Scope) -> [FileChangeGroup] {
        let lastTurnID = thread.turns.last?.id
        let changes = thread.liveChanges(turnID: scope == .thisTurn ? lastTurnID : nil)
        var order: [String] = []
        var byPath: [String: [FileChange]] = [:]
        for c in changes {
            if byPath[c.absolutePath] == nil { order.append(c.absolutePath) }
            byPath[c.absolutePath, default: []].append(c)
        }
        return order.compactMap { path in
            guard let list = byPath[path], !list.isEmpty else { return nil }
            // `list` is newest-first (liveChanges is reversed).
            let latest = list.first!
            let earliest = list.last!
            let net = ToolExecutor.unifiedDiff(old: earliest.oldContent ?? "", new: latest.newContent ?? "")
            let counts = ToolExecutor.diffCounts(net)
            let kind: FileChangeKind = earliest.kind == .created ? .created
                : (latest.kind == .deleted ? .deleted : .modified)
            return FileChangeGroup(
                absolutePath: path, path: latest.path, kind: kind,
                additions: counts.add, deletions: counts.remove, netDiff: net,
                timestamp: latest.timestamp,
                pending: list.contains { $0.status == .pending },
                accepted: list.allSatisfy { $0.status == .accepted })
        }
    }

    private var totalAdditions: Int { cachedGroups.reduce(0) { $0 + $1.additions } }
    private var totalDeletions: Int { cachedGroups.reduce(0) { $0 + $1.deletions } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !embeddedInRail {
                header
            }

            if !embeddedInRail {
                summaryBar
                Divider().opacity(0.5)
            }

            if cachedGroups.isEmpty {
                emptyState
            } else if embeddedInRail {
                embeddedBody
            } else {
                legacyList
            }
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 320, idealWidth: 360, maxWidth: 400))
        .background(embeddedInRail ? Theme.panelBackground : Theme.sheetBackground)
        .onAppear { cachedGroups = rebuildGroups(); selectDefaultFile() }
        .onChange(of: thread.fileChanges) { cachedGroups = rebuildGroups(); selectDefaultFile() }
        .onChange(of: scope.wrappedValue) { cachedGroups = rebuildGroups(); selectDefaultFile() }
        .onChange(of: thread.turns.count) { cachedGroups = rebuildGroups() }
    }

    private var filteredGroups: [FileChangeGroup] {
        guard !filter.isEmpty else { return cachedGroups }
        return cachedGroups.filter { $0.path.localizedCaseInsensitiveContains(filter) }
    }

    private func selectDefaultFile() {
        if selectedPath == nil || !cachedGroups.contains(where: { $0.absolutePath == selectedPath }) {
            selectedPath = cachedGroups.first?.absolutePath
        }
    }

    private var selectedGroup: FileChangeGroup? {
        guard let selectedPath else { return cachedGroups.first }
        return cachedGroups.first { $0.absolutePath == selectedPath }
    }

    private var embeddedBody: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                if let group = selectedGroup {
                    HStack(spacing: 8) {
                        Text(group.path)
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                        if group.additions > 0 {
                            Text("+\(group.additions)").font(Theme.mono(11)).foregroundStyle(Theme.diffAdd)
                        }
                        if group.deletions > 0 {
                            Text("-\(group.deletions)").font(Theme.mono(11)).foregroundStyle(Theme.diffRemove)
                        }
                        Button { appState.openFile(group.absolutePath) } label: {
                            Image(systemName: "arrow.up.forward.square")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    Divider().opacity(0.5)

                    ScrollView {
                        if group.netDiff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("（无文本差异）")
                                .font(Theme.mono(11))
                                .foregroundStyle(.tertiary)
                                .padding(12)
                        } else {
                            ReviewDiffPane(diffText: group.netDiff, isNewFile: group.kind == .created)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    embeddedActionBar(for: group)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.5)

            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                    TextField("筛选文件…", text: $filter)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                Divider().opacity(0.5)

                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredGroups) { group in
                            ReviewFileRow(
                                group: group,
                                isSelected: group.absolutePath == selectedPath
                            ) {
                                selectedPath = group.absolutePath
                            }
                        }
                    }
                    .padding(8)
                }
            }
            .frame(width: 168)
            .background(Theme.rightToolRailCardFill)
        }
    }

    private func embeddedActionBar(for group: FileChangeGroup) -> some View {
        HStack(spacing: 8) {
            if group.pending {
                Button("接受") {
                    appState.acceptFile(absolutePath: group.absolutePath, in: thread)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                Button("撤销", role: .destructive) {
                    appState.revertFile(absolutePath: group.absolutePath, in: thread)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            } else {
                StatusPill(
                    text: group.accepted ? "已接受" : "已撤销",
                    color: group.accepted ? Theme.success : Theme.muted,
                    systemImage: group.accepted ? "checkmark" : "arrow.uturn.backward"
                )
            }
            Spacer()
            Button("在访达中显示") { appState.revealInFinder(group.absolutePath) }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.rightToolRailCardFill)
    }

    private var legacyList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(cachedGroups) { group in
                    FileChangeRow(
                        group: group,
                        onOpen: { appState.openFile(group.absolutePath) },
                        onReveal: { appState.revealInFinder(group.absolutePath) },
                        onAccept: { appState.acceptFile(absolutePath: group.absolutePath, in: thread) },
                        onRevert: { appState.revertFile(absolutePath: group.absolutePath, in: thread) }
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .scrollContentBackground(.hidden)
    }

    private var header: some View {
        HStack {
            Label("变更", systemImage: "doc.badge.gearshape")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
        }
        .frame(height: 50)
        .padding(.horizontal, 16)
    }

    private var summaryBar: some View {
        VStack(spacing: 8) {
            Picker("", selection: scope) {
                ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack(spacing: 10) {
                let created = cachedGroups.filter { $0.kind == .created }.count
                let modified = cachedGroups.filter { $0.kind == .modified }.count
                let deleted = cachedGroups.filter { $0.kind == .deleted }.count
                ChangeStat(symbol: "plus.circle", color: Theme.diffAdd, label: "新增", value: created)
                ChangeStat(symbol: "pencil.circle", color: Theme.running, label: "修改", value: modified)
                ChangeStat(symbol: "minus.circle", color: Theme.diffRemove, label: "删除", value: deleted)
                Spacer()
                if cachedGroups.contains(where: { $0.pending }) {
                    Button("全部接受") {
                        appState.acceptAllChanges(in: thread, turnID: scope.wrappedValue == .thisTurn ? lastTurnID : nil)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "doc.on.doc")
                .font(.system(size: 24))
                .foregroundStyle(.quaternary)
            Text("暂无变更")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Text("智能体写入或编辑文件后，\n会在这里集中展示，可接受或撤销。")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Embedded review widgets

private struct ReviewFileRow: View {
    let group: FileChangeGroup
    let isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: group.kind.sfSymbol)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
                Text(group.fileName)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(isSelected ? Theme.subtleFill : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
    }
}

private struct ReviewDiffPane: View {
    let diffText: String
    var isNewFile: Bool = false

    private var lines: [ReviewDiffLine] {
        diffText.components(separatedBy: "\n").enumerated().map { index, raw in
            if raw.hasPrefix("+ ") {
                return ReviewDiffLine(number: index + 1, kind: .add, text: String(raw.dropFirst(2)))
            }
            if raw.hasPrefix("- ") {
                return ReviewDiffLine(number: index + 1, kind: .remove, text: String(raw.dropFirst(2)))
            }
            if raw.hasPrefix("  ") {
                return ReviewDiffLine(number: index + 1, kind: .context, text: String(raw.dropFirst(2)))
            }
            return ReviewDiffLine(number: index + 1, kind: .context, text: raw)
        }
    }

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        Text("\(index + 1)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .frame(width: 32, alignment: .trailing)
                            .padding(.vertical, 1)
                            .background(lineBackground(line.kind))
                    }
                }

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line.text.isEmpty ? " " : line.text)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(lineColor(line.kind))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 1)
                            .background(lineBackground(line.kind))
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(.vertical, 8)
        }
        .background(isNewFile ? Theme.diffAddBg.opacity(0.35) : Theme.panelBackground)
    }

    private func lineColor(_ kind: ReviewDiffLine.Kind) -> Color {
        switch kind {
        case .add: return Theme.diffAdd
        case .remove: return Theme.diffRemove
        case .context: return Theme.codeText
        }
    }

    private func lineBackground(_ kind: ReviewDiffLine.Kind) -> Color {
        switch kind {
        case .add: return Theme.diffAddBg
        case .remove: return Theme.diffRemoveBg
        case .context: return .clear
        }
    }
}

private struct ReviewDiffLine {
    enum Kind { case add, remove, context }
    let number: Int
    let kind: Kind
    let text: String
}

private struct ChangeStat: View {
    let symbol: String
    let color: Color
    let label: String
    let value: Int
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(color)
            Text("\(value)").font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(value == 0 ? .secondary : .primary)
        }
        .help(label)
    }
}

// MARK: - File change row

private struct FileChangeRow: View {
    let group: FileChangeGroup
    var onOpen: () -> Void
    var onReveal: () -> Void
    var onAccept: () -> Void
    var onRevert: () -> Void
    @State private var expanded = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: group.kind.sfSymbol)
                        .font(.system(size: 13))
                        .foregroundStyle(kindColor)
                        .frame(width: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.fileName)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1).truncationMode(.middle)
                        Text(group.dirName)
                            .font(Theme.mono(10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1).truncationMode(.head)
                    }
                    Spacer(minLength: 6)
                    if group.additions > 0 {
                        Text("+\(group.additions)").font(Theme.mono(11)).foregroundStyle(Theme.diffAdd)
                    }
                    if group.deletions > 0 {
                        Text("-\(group.deletions)").font(Theme.mono(11)).foregroundStyle(Theme.diffRemove)
                    }
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    if group.netDiff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("（无文本差异）").font(Theme.mono(11)).foregroundStyle(.tertiary)
                    } else {
                        DiffView(diffText: group.netDiff)
                    }
                    actionBar
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .background(rowBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.hairline, lineWidth: 1))
        .onHover { hovering = $0 }
    }

    private var actionBar: some View {
        HStack(spacing: 8) {
            if group.pending {
                Button("接受", action: onAccept)
                    .buttonStyle(.borderedProminent).controlSize(.small)
                Button("撤销", role: .destructive, action: onRevert)
                    .buttonStyle(.bordered).controlSize(.small)
            } else {
                StatusPill(text: group.accepted ? "已接受" : "已撤销",
                           color: group.accepted ? Theme.success : Theme.muted,
                           systemImage: group.accepted ? "checkmark" : "arrow.uturn.backward")
            }
            Spacer()
            Button(action: onOpen) { Image(systemName: "arrow.up.forward.app") }
                .buttonStyle(.plain).controlSize(.small).help("打开文件")
            Button(action: onReveal) { Image(systemName: "folder") }
                .buttonStyle(.plain).controlSize(.small).help("在访达中显示")
        }
    }

    private var kindColor: Color {
        switch group.kind {
        case .created:  return Theme.diffAdd
        case .modified: return Theme.running
        case .deleted:  return Theme.diffRemove
        }
    }

    private var rowBackground: Color {
        hovering ? Theme.hoverFill : Theme.subtleFill
    }
}

// MARK: - Shared chrome widgets

struct ChangesScopeMenu: View {
    @Binding var scope: ChangesPanelView.Scope

    var body: some View {
        Menu {
            ForEach(ChangesPanelView.Scope.allCases) { s in
                Button(s.embeddedLabel) { scope = s }
            }
        } label: {
            HStack(spacing: 4) {
                Text(scope.embeddedLabel)
                    .font(.system(size: 12, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(.primary)
        }
        .menuStyle(.borderlessButton)
    }
}

struct ChangesDiffStats: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 6) {
            Text("+\(additions)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.diffAdd)
            Text("-\(deletions)")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.diffRemove)
        }
    }
}

private extension FileChangeGroup {
    var fileName: String { (path as NSString).lastPathComponent }
    var dirName: String {
        let dir = (path as NSString).deletingLastPathComponent
        return dir.isEmpty ? path : dir
    }
}
