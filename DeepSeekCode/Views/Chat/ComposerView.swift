import SwiftUI

// MARK: - Composer
// Lightweight floating composer card (Codex/ChatGPT style): compact height, a
// soft neutral outline, no focus tint. Bottom toolbar:
// attach + approval on the left, model + thinking + send on the right.

struct ComposerView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    @Binding var text: String
    @Binding var attachments: [ComposerAttachment]
    var onSend: () -> Void
    var onCancel: () -> Void

    @State private var focused = false
    @State private var mentionQuery: String?
    @State private var fileIndex: [String] = []

    private var isStreaming: Bool { thread.isStreaming }
    private var canSend: Bool {
        (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty) && !isStreaming
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let query = mentionQuery, !mentionMatches(query).isEmpty {
                mentionList(query)
            }
            if !attachments.isEmpty {
                attachmentChips
            }
            composerBox
            bottomBar
        }
    }

    // MARK: Main box

    private var composerBox: some View {
        VStack(spacing: 6) {
            inputSurface
            toolbar
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: Theme.rComposer)
                .fill(Theme.elevatedBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.rComposer)
                .stroke(Color.primary.opacity(focused ? 0.18 : 0.12), lineWidth: 1.2)
        )
        .shadow(color: .black.opacity(0.04), radius: 16, x: 0, y: 5)
        .animation(.easeOut(duration: 0.15), value: focused)
    }

    private var inputSurface: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("描述你想做的事，或输入 /plan /review /fix /explain")
                    .foregroundStyle(.tertiary)
                    .font(.system(size: 14))
                    .allowsHitTesting(false)
            }
            ComposerTextView(
                text: $text,
                isFocused: $focused,
                onChange: { updateMention() },
                onSubmit: {
                    if mentionQuery != nil, let first = mentionMatches(mentionQuery ?? "").first {
                        selectMention(first); return
                    }
                    if canSend { onSend() }
                },
                onEscape: {
                    if mentionQuery != nil { mentionQuery = nil; return true }
                    return false
                }
            )
            .frame(minHeight: 28, maxHeight: 56)
        }
        .frame(minHeight: 32, maxHeight: 60)
        .padding(.top, 1)
        .padding(.horizontal, 4)
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 8) {
            Menu {
                Button { addImage() } label: { Label("添加图片", systemImage: "photo") }
                Button { addFile() } label: { Label("引用文件", systemImage: "doc.text") }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .medium))
                    Text("附件")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Theme.subtleFill, in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("添加附件")

            approvalMenu

            Spacer(minLength: 6)

            modelMenu
            reasoningEffortMenu
            sendButton
        }
    }

    private var approvalMenu: some View {
        Menu {
            Picker("批准策略", selection: Binding(
                get: { appState.agentSettings.approvalPolicy },
                set: { appState.agentSettings.approvalPolicy = $0 })) {
                ForEach(ApprovalPolicy.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised").font(.system(size: 10))
                Text(appState.agentSettings.approvalPolicy.label).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.subtleFill, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var modelMenu: some View {
        Menu {
            ForEach(DeepSeekModel.allCases) { model in
                Button {
                    appState.selectedModel = model
                } label: {
                    if model == appState.selectedModel {
                        Label(model.displayName, systemImage: "checkmark")
                    } else {
                        Text(model.displayName)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                Text(appState.selectedModel.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(.clear, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("模型")
    }

    private var reasoningEffortMenu: some View {
        Menu {
            ForEach(ReasoningEffort.allCases) { effort in
                Button {
                    appState.agentSettings.reasoningEffort = effort
                } label: {
                    if effort == appState.agentSettings.reasoningEffort {
                        Label(effort.label, systemImage: "checkmark")
                    } else {
                        Text(effort.label)
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                Text(appState.agentSettings.reasoningEffort.label)
                    .font(.system(size: 12, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(.clear, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("思考程度")
    }

    private var sendButton: some View {
        Group {
            if isStreaming {
                Button(action: onCancel) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Theme.failure, in: Circle())
                }
                .buttonStyle(.plain)
                .help("停止")
            } else {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(canSend ? .white : Color.secondary)
                        .frame(width: 30, height: 30)
                        .background(canSend ? Color(nsColor: .labelColor) : Theme.subtleFill, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .help("发送（回车）")
            }
        }
    }

    // Bottom status bar (Codex style): workspace · mode · git branch on the left,
    // a compact token/cost readout on the right.
    private var bottomBar: some View {
        HStack(spacing: 6) {
            workspaceChip
            modeChip
            if let branch = WorkspaceAccess.gitBranch(for: thread.workspacePath) {
                branchChip(branch)
            }

            Spacer(minLength: 8)

            if thread.isCompacting {
                compactingChip
            }

            Text("缓存命中 \(Int((thread.cacheHitRate * 100).rounded()))%")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .help("prompt-cache 命中率（命中 token / 总输入 token）")

            Text("\(formatTokens(thread.totalUsageTokens)) tok · \(formatCost(thread.estimatedCost(model: appState.selectedModel)))")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 6)
        .padding(.top, 1)
    }

    private var compactingChip: some View {
        HStack(spacing: 5) {
            ProgressView().controlSize(.small).scaleEffect(0.7)
            Text("压缩中…").font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .help("正在压缩上下文以节省 token 并保持缓存命中")
        .transition(.opacity)
    }

    private var workspaceChip: some View {
        Menu {
            Button {
                if let path = WorkspaceAccess.pickFolder() { appState.setWorkspace(path, for: thread) }
            } label: { Label("选择工作区…", systemImage: "folder.badge.plus") }
            if thread.workspacePath != nil {
                Button(role: .destructive) { appState.setWorkspace(nil, for: thread) } label: {
                    Label("清除工作区", systemImage: "xmark")
                }
            }
        } label: {
            statusChipLabel(icon: "folder", text: WorkspaceAccess.label(for: thread.workspacePath))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("工作区")
    }

    private var modeChip: some View {
        Menu {
            Picker("模式", selection: Binding(
                get: { thread.mode },
                set: { thread.mode = $0; appState.persist() })) {
                ForEach(ThreadMode.allCases) { mode in
                    Text(mode == .code ? "代码模式" : "计划模式").tag(mode)
                }
            }
        } label: {
            statusChipLabel(icon: "laptopcomputer",
                            text: thread.mode == .code ? "代码模式" : "计划模式")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("运行模式")
    }

    private func branchChip(_ branch: String) -> some View {
        statusChipLabel(icon: "arrow.triangle.branch", text: branch)
            .help("当前 Git 分支")
    }

    private func statusChipLabel(icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .medium))
            Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Theme.subtleFill.opacity(0.6), in: Capsule())
    }

    private func formatTokens(_ n: Int) -> String {
        if n >= 1_000_000 { return String(format: "%.1fM", Double(n) / 1_000_000) }
        if n >= 1_000 { return String(format: "%.1fk", Double(n) / 1_000) }
        return "\(n)"
    }

    private func formatCost(_ c: Double) -> String {
        c < 1 ? String(format: "¥%.4f", c) : String(format: "¥%.2f", c)
    }

    // MARK: Attachment chips

    private var attachmentChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(attachments) { att in
                    HStack(spacing: 6) {
                        if case .image(_, let data, _) = att, let img = NSImage(data: data) {
                            Image(nsImage: img).resizable().scaledToFill()
                                .frame(width: 18, height: 18).clipShape(RoundedRectangle(cornerRadius: 4))
                        } else {
                            Image(systemName: "doc.text").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Text(att.displayName).font(.system(size: 11)).lineLimit(1)
                        Button { attachments.removeAll { $0.id == att.id } } label: {
                            Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(Theme.subtleFill, in: Capsule())
                }
            }
            .padding(.horizontal, 4)
        }
    }

    // MARK: @-mention list

    private func mentionList(_ query: String) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(mentionMatches(query).prefix(8), id: \.self) { rel in
                    Button { selectMention(rel) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc").font(.system(size: 11)).foregroundStyle(.secondary)
                            Text(rel).font(Theme.mono(12)).lineLimit(1).truncationMode(.middle)
                            Spacer()
                        }
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: 460, alignment: .leading)
    }

    private func mentionMatches(_ query: String) -> [String] {
        let q = query.lowercased()
        if q.isEmpty { return Array(fileIndex.prefix(8)) }
        return fileIndex.filter { $0.lowercased().contains(q) }
    }

    private func updateMention() {
        guard let r = text.range(of: "@", options: .backwards) else { mentionQuery = nil; return }
        let after = text[r.upperBound...]
        if after.contains(" ") || after.contains("\n") { mentionQuery = nil; return }
        if fileIndex.isEmpty, let ws = thread.workspacePath {
            fileIndex = WorkspaceAccess.listFiles(in: ws)
        }
        mentionQuery = String(after)
    }

    private func selectMention(_ rel: String) {
        if let r = text.range(of: "@", options: .backwards) {
            text.removeSubrange(r.lowerBound..<text.endIndex)
        }
        if let ws = thread.workspacePath {
            let full = (ws as NSString).appendingPathComponent(rel)
            if !attachments.contains(where: { $0.id == "f:" + full }) {
                attachments.append(.file(path: full))
            }
        }
        mentionQuery = nil
    }

    // MARK: Attachment actions

    private func addImage() {
        guard let url = WorkspaceAccess.pickImage(), let data = try? Data(contentsOf: url) else { return }
        attachments.append(.image(id: UUID(), data: data, name: url.lastPathComponent))
    }

    private func addFile() {
        guard let path = WorkspaceAccess.pickFile(in: thread.workspacePath) else { return }
        if !attachments.contains(where: { $0.id == "f:" + path }) {
            attachments.append(.file(path: path))
        }
    }
}

// MARK: - Composer text view
// A thin NSTextView wrapper with zeroed text-container insets so the cursor and
// the placeholder share the exact same origin (SwiftUI's TextEditor adds its own
// internal insets, which caused the cursor/placeholder misalignment).

struct ComposerTextView: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var onChange: () -> Void
    var onSubmit: () -> Void
    var onEscape: () -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false

        guard let tv = scroll.documentView as? NSTextView else { return scroll }
        tv.delegate = context.coordinator
        tv.string = text
        tv.font = .systemFont(ofSize: 14)
        tv.textColor = .labelColor
        tv.isRichText = false
        tv.drawsBackground = false
        tv.allowsUndo = true
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        return scroll
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let tv = nsView.documentView as? NSTextView else { return }
        if tv.string != text {
            tv.string = text
        }
        if tv.font?.pointSize != 14 {
            tv.font = .systemFont(ofSize: 14)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        let parent: ComposerTextView
        init(_ parent: ComposerTextView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            parent.text = tv.string
            parent.onChange()
        }

        func textDidBeginEditing(_ notification: Notification) {
            DispatchQueue.main.async { self.parent.isFocused = true }
        }

        func textDidEndEditing(_ notification: Notification) {
            DispatchQueue.main.async { self.parent.isFocused = false }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) {
                if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                    textView.insertNewlineIgnoringFieldEditor(nil)
                    return true
                }
                parent.onSubmit()
                return true
            }
            if selector == #selector(NSResponder.cancelOperation(_:)) {
                return parent.onEscape()
            }
            return false
        }
    }
}
