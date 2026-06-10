import SwiftUI

struct ArchiveSettingsPanel: View {
    @Environment(AppState.self) private var appState
    @State private var pendingDelete: ChatThread?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if appState.archivedThreads.isEmpty {
                emptyState
            } else {
                toolbar
                ForEach(appState.archivedThreads) { thread in
                    archivedRow(thread)
                }
            }
        }
        .alert("永久删除对话？", isPresented: deleteAlertBinding) {
            Button("取消", role: .cancel) { pendingDelete = nil }
            Button("删除", role: .destructive) {
                if let thread = pendingDelete {
                    appState.deleteThread(thread)
                }
                pendingDelete = nil
            }
        } message: {
            if let thread = pendingDelete {
                Text("「\(thread.title)」将被永久删除，无法恢复。")
            }
        }
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("暂无归档对话")
                .font(.system(size: 13, weight: .medium))
            Text("在侧边栏右键对话，或使用 /archive 命令，可将对话移入归档。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Text("\(appState.archivedThreads.count) 个归档对话")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Spacer()
            Button("全部恢复") { restoreAll() }
                .controlSize(.small)
            Button("清空归档", role: .destructive) { clearAll() }
                .controlSize(.small)
        }
    }

    private func archivedRow(_ thread: ChatThread) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(thread.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(shortRelative(thread.createdAt))
                    Text("·")
                    Text("\(thread.messages.count) 条消息")
                    if let ws = thread.workspacePath, !ws.isEmpty {
                        Text("·")
                        Text(WorkspaceAccess.label(for: ws))
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Button("恢复") {
                appState.restoreThread(thread)
            }
            .controlSize(.small)

            Button(role: .destructive) {
                pendingDelete = thread
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8)
    }

    private var deleteAlertBinding: Binding<Bool> {
        Binding(
            get: { pendingDelete != nil },
            set: { if !$0 { pendingDelete = nil } }
        )
    }

    private func restoreAll() {
        let threads = appState.archivedThreads
        for thread in threads {
            appState.restoreThread(thread)
        }
    }

    private func clearAll() {
        let threads = appState.archivedThreads
        for thread in threads {
            appState.deleteThread(thread)
        }
    }

    private func shortRelative(_ date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 60 { return "刚刚" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) 分钟前" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) 小时前" }
        let days = hours / 24
        if days < 7 { return "\(days) 天前" }
        let weeks = days / 7
        if weeks < 5 { return "\(weeks) 周前" }
        let months = days / 30
        if months < 12 { return "\(months) 个月前" }
        return "\(days / 365) 年前"
    }
}
