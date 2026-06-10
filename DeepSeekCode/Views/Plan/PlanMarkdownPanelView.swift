import SwiftUI

struct PlanMarkdownPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    @State private var markdown = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("计划文档", systemImage: "doc.richtext")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("同步 Todo") {
                    PlanFileService.syncFromTodos(thread.todos, workspace: thread.workspacePath, threadId: thread.id)
                    reload()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider()
            TextEditor(text: $markdown)
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(8)
                .onAppear { reload() }
                .onChange(of: markdown) { _, v in
                    PlanFileService.write(v, workspace: thread.workspacePath, threadId: thread.id)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panelBackground)
    }

    private func reload() {
        markdown = PlanFileService.read(workspace: thread.workspacePath, threadId: thread.id)
    }
}
