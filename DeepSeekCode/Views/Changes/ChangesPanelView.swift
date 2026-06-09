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

    enum Scope: String, CaseIterable, Identifiable { case thisTurn = "本轮", all = "全部"; var id: String { rawValue } }
    @State private var scope: Scope = .all

    private var lastTurnID: UUID? { thread.turns.last?.id }

    private var groups: [FileChangeGroup] {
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            summaryBar
            Divider().opacity(0.5)
            if groups.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(groups) { group in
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
        }
        .frame(minWidth: 320, idealWidth: 360, maxWidth: 400)
        .background(Theme.panelBackground)
    }

    private var header: some View {
        HStack {
            Label("变更", systemImage: "doc.badge.gearshape")
                .font(.system(size: 14, weight: .semibold))
            Spacer()
            Button {
                withAnimation(.easeOut(duration: 0.18)) { appState.showChangesPanel = false }
            } label: {
                Image(systemName: "sidebar.right").foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("收起面板")
        }
        .frame(height: 50)
        .padding(.horizontal, 16)
    }

    private var summaryBar: some View {
        VStack(spacing: 8) {
            Picker("", selection: $scope) {
                ForEach(Scope.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            HStack(spacing: 10) {
                let created = groups.filter { $0.kind == .created }.count
                let modified = groups.filter { $0.kind == .modified }.count
                let deleted = groups.filter { $0.kind == .deleted }.count
                ChangeStat(symbol: "plus.circle", color: Theme.diffAdd, label: "新增", value: created)
                ChangeStat(symbol: "pencil.circle", color: Theme.running, label: "修改", value: modified)
                ChangeStat(symbol: "minus.circle", color: Theme.diffRemove, label: "删除", value: deleted)
                Spacer()
                if groups.contains(where: { $0.pending }) {
                    Button("全部接受") {
                        appState.acceptAllChanges(in: thread, turnID: scope == .thisTurn ? lastTurnID : nil)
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

private extension FileChangeGroup {
    var fileName: String { (path as NSString).lastPathComponent }
    var dirName: String {
        let dir = (path as NSString).deletingLastPathComponent
        return dir.isEmpty ? path : dir
    }
}
