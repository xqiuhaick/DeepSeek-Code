import SwiftUI

struct FilesRailPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread

    var body: some View {
        VStack(spacing: 0) {
            chrome
            Divider().opacity(0.5)

            if appState.showFilePreviewPanel {
                FilePreviewPanelView(thread: thread, embeddedInRail: true)
            } else {
                FileTreePanelView(thread: thread, embeddedInRail: true)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.panelBackground)
    }

    private var chrome: some View {
        HStack(spacing: 8) {
            if appState.showFilePreviewPanel {
                Button(action: backToTree) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("返回文件列表")
            }

            HStack(spacing: 5) {
                Image(systemName: "folder")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(titleText)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.subtleFill, in: Capsule())

            Spacer(minLength: 0)

            if !appState.showFilePreviewPanel {
                Button { reloadFileTree() } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("刷新文件树")
            }

            Button {
                withAnimation(.easeOut(duration: 0.18)) { appState.closeActiveRightTool() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("关闭文件")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.rightToolRailSurface)
    }

    private var titleText: String {
        if appState.showFilePreviewPanel, let path = appState.selectedPreviewPath {
            return (path as NSString).lastPathComponent
        }
        return "文件"
    }

    private func backToTree() {
        withAnimation(.easeOut(duration: 0.18)) {
            appState.showFilePreviewPanel = false
            appState.selectedPreviewPath = nil
        }
    }

    private func reloadFileTree() {
        NotificationCenter.default.post(name: .rightRailReloadFileTree, object: nil)
    }
}
