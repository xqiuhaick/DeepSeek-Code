import SwiftUI

struct FilePreviewPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    var embeddedInRail: Bool = false
    @State private var content: String = ""
    @State private var loadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !embeddedInRail {
                header
                Divider()
            }
            if let err = loadError {
                Text(err).foregroundStyle(Theme.failure).padding()
            } else if embeddedInRail, appState.selectedPreviewPath == nil {
                emptyPreviewState
            } else {
                ScrollView {
                    Text(SyntaxHighlighter.highlight(content, path: appState.selectedPreviewPath ?? ""))
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
            }
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 320, idealWidth: 420, maxWidth: 560))
        .background(embeddedInRail ? Theme.panelBackground : Theme.panelBackground)
        .onAppear { reload() }
        .onChange(of: appState.selectedPreviewPath) { reload() }
        .onChange(of: thread.workspacePath) { reload() }
    }

    private var emptyPreviewState: some View {
        VStack(spacing: 8) {
            Image(systemName: "doc.text")
                .font(.system(size: 24))
                .foregroundStyle(.tertiary)
            Text("打开文件")
                .font(.system(size: 13, weight: .medium))
            Text("从文件列表中选择文件")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text(appState.selectedPreviewPath ?? "预览")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Spacer()
            Menu {
                ForEach(ExternalEditor.allCases) { editor in
                    Button(editor.label) { openIn(editor) }
                }
            } label: {
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 11))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func reload() {
        guard let path = appState.selectedPreviewPath,
              let ws = thread.workspacePath else {
            content = ""
            loadError = "未选择文件"
            return
        }
        if let text = FileTreeService.readPreview(path: path, workspace: ws) {
            content = text
            loadError = nil
        } else {
            content = ""
            loadError = "无法读取文件"
        }
    }

    private func openIn(_ editor: ExternalEditor) {
        guard let path = appState.selectedPreviewPath,
              let ws = thread.workspacePath else { return }
        let abs = (ws as NSString).appendingPathComponent(path)
        editor.open(path: abs)
    }
}
