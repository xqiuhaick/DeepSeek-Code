import SwiftUI

struct FileTreePanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    var embeddedInRail: Bool = false
    @State private var nodes: [FileTreeNode] = []
    @State private var expanded: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !embeddedInRail {
                header
                Divider()
            }
            if thread.workspacePath == nil {
                emptyState("请先选择工作区")
            } else if nodes.isEmpty {
                emptyState("空目录")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(nodes) { node in
                            FileTreeNodeRow(node: node, depth: 0, expanded: $expanded) { path in
                                withAnimation(.easeOut(duration: 0.18)) {
                                    appState.previewWorkspaceFile(path, workspace: thread.workspacePath)
                                }
                            }
                        }
                    }
                    .padding(8)
                }
            }
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 220, idealWidth: 260, maxWidth: 320))
        .background(embeddedInRail ? Theme.panelBackground : Theme.panelBackground)
        .onAppear { reload() }
        .onChange(of: thread.workspacePath) { reload() }
        .onReceive(NotificationCenter.default.publisher(for: .rightRailReloadFileTree)) { _ in reload() }
    }

    private var header: some View {
        HStack {
            Text("文件")
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Button { reload() } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func reload() {
        nodes = FileTreeService.buildTree(workspace: thread.workspacePath)
    }

}

private struct FileTreeNodeRow: View {
    let node: FileTreeNode
    let depth: Int
    @Binding var expanded: Set<String>
    var onSelectFile: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                if node.isDirectory {
                    if expanded.contains(node.path) { expanded.remove(node.path) }
                    else { expanded.insert(node.path) }
                } else {
                    onSelectFile(node.path)
                }
            } label: {
                HStack(spacing: 6) {
                    Color.clear.frame(width: CGFloat(depth) * 12)
                    Image(systemName: node.isDirectory
                          ? (expanded.contains(node.path) ? "folder.fill" : "folder")
                          : "doc.text")
                        .font(.system(size: 12))
                        .foregroundStyle(node.isDirectory ? .secondary : .primary)
                    Text(node.name)
                        .font(.system(size: 12))
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.vertical, 3)
                .padding(.horizontal, 6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if node.isDirectory, expanded.contains(node.path), let children = node.children {
                ForEach(children) { child in
                    FileTreeNodeRow(node: child, depth: depth + 1, expanded: $expanded, onSelectFile: onSelectFile)
                }
            }
        }
    }
}
