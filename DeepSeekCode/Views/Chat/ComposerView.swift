import SwiftUI

// MARK: - Composer
// Codex-style floating card: input on top, inline toolbar (+ · permission · model · send),
// workspace / mode / branch chips below the card.

struct ComposerView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    @Binding var text: String
    @Binding var attachments: [ComposerAttachment]
    var onSend: () -> Void
    var onCancel: () -> Void
    var onSteer: ((String) -> Void)? = nil

    @State private var focused = false
    @State private var steerText = ""
    @State private var showSteerField = false
    @State private var mentionQuery: String?
    @State private var fileIndex: [String] = []
    @State private var showModelPicker = false
    @State private var modelPickerPage: ModelPickerPage = .reasoning
    @State private var showAccessPicker = false
    @State private var slashSuggestions: [SlashSuggestion] = []

    private var isStreaming: Bool { thread.isStreaming }
    private var canSend: Bool {
        (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty) && !isStreaming
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let query = mentionQuery, !mentionMatches(query).isEmpty {
                mentionList(query)
            }
            if text.hasPrefix("/"), !slashSuggestions.isEmpty {
                slashList
            }
            if !attachments.isEmpty {
                attachmentChips
            }
            if showSteerField && isStreaming {
                HStack(spacing: 8) {
                    TextField("中途注入指令 (Steer)…", text: $steerText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    Button("注入") {
                        let t = steerText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return }
                        onSteer?(t)
                        steerText = ""
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(8)
                .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 8))
            }
            composerBox
            bottomBar
        }
    }

    // MARK: Main box

    private var composerBox: some View {
        VStack(spacing: 4) {
            inputSurface
                .frame(maxHeight: .infinity)
            toolbar
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(height: 100)
        .background(
            RoundedRectangle(cornerRadius: Theme.rComposer)
                .fill(Theme.elevatedBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.rComposer)
                .stroke(Color.primary.opacity(focused ? 0.16 : 0.10), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.05), radius: 20, x: 0, y: 6)
        .animation(.easeOut(duration: 0.15), value: focused)
    }

    private var inputSurface: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text("随心输入")
                    .foregroundStyle(.tertiary)
                    .font(.system(size: 15))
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
            .frame(maxHeight: .infinity)
        }
        .frame(maxHeight: .infinity)
        .padding(.horizontal, 2)
    }

    // MARK: Toolbar

    private var toolbar: some View {
        HStack(spacing: 10) {
            attachButton
            permissionMenu
            Spacer(minLength: 8)
            modelReasoningPicker
            sendButton
        }
    }

    private var attachButton: some View {
        Menu {
            Button { addImage() } label: { Label("添加图片", systemImage: "photo") }
            Button { addFile() } label: { Label("引用文件", systemImage: "doc.text") }
        } label: {
            ComposerHoverIcon(systemImage: "plus", size: 17)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("添加附件")
    }

    private var permissionMenu: some View {
        let preset = currentAccessPreset
        return Button { showAccessPicker.toggle() } label: {
            ComposerHoverPill {
                HStack(spacing: 5) {
                    if preset == .fullAccess {
                        Image(systemName: preset.sfSymbol)
                            .font(.system(size: 12, weight: .medium))
                    }
                    Text(preset.label)
                        .font(.system(size: 13, weight: .medium))
                }
                .foregroundStyle(permissionTint(for: preset))
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showAccessPicker, arrowEdge: .bottom) {
            AccessPresetPicker(onDismiss: { showAccessPicker = false })
                .environment(appState)
                .padding(4)
        }
        .help("访问权限与批准方式")
    }

    private var currentAccessPreset: AccessPreset {
        AccessPreset.matching(
            permission: appState.agentSettings.permissionMode,
            approval: appState.agentSettings.approvalPolicy
        )
    }

    private func permissionTint(for preset: AccessPreset) -> Color {
        preset == .fullAccess ? Theme.failure : .secondary
    }

    private var modelReasoningPicker: some View {
        Button {
            modelPickerPage = .model
            showModelPicker.toggle()
        } label: {
            ComposerHoverPill {
                HStack(spacing: 4) {
                    Text(appState.selectedModel.shortDisplayName)
                        .foregroundStyle(.primary)
                    Text(appState.agentSettings.reasoningEffort.label)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(1)
        .popover(isPresented: $showModelPicker, arrowEdge: .bottom) {
            ModelReasoningPicker(page: $modelPickerPage, onDismiss: { showModelPicker = false })
                .environment(appState)
                .padding(4)
        }
        .help("模型与推理")
    }

    private var sendButton: some View {
        Group {
            if isStreaming {
                Button {
                    showSteerField.toggle()
                } label: {
                    ComposerHoverIcon(systemImage: "arrow.turn.down.right", size: 15)
                }
                .buttonStyle(.plain)
                .help("中途注入指令")
                ComposerHoverCircleButton(
                    systemImage: "stop.fill",
                    iconSize: 11,
                    iconWeight: .bold,
                    foreground: .white,
                    fill: Theme.failure,
                    action: onCancel
                )
                .help("停止")
            } else {
                ComposerHoverCircleButton(
                    systemImage: "arrow.up",
                    iconSize: 13,
                    iconWeight: .bold,
                    foreground: canSend ? .white : Color.secondary.opacity(0.7),
                    fill: canSend ? Color(nsColor: .labelColor) : Theme.subtleFill,
                    hoverFill: canSend ? Color(nsColor: .labelColor).opacity(0.82) : Theme.composerControlHover,
                    action: onSend
                )
                .disabled(!canSend)
                .help("发送（回车）")
            }
        }
    }

    // Bottom status bar: workspace · mode · git branch.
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
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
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
            ForEach(ThreadMode.allCases) { mode in
                Button {
                    thread.mode = mode
                    appState.persist()
                } label: {
                    HStack {
                        Text(mode == .code ? "代码模式" : "计划模式")
                        if thread.mode == mode {
                            Image(systemName: "checkmark")
                        }
                    }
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
        Menu {
            ForEach(GitService.listBranches(workspace: thread.workspacePath)) { b in
                Button {
                    if let err = GitService.checkout(branch: b.name, workspace: thread.workspacePath) {
                        NSLog("git checkout failed: \(err)")
                    }
                } label: {
                    HStack {
                        Text(b.name)
                        if b.isCurrent { Image(systemName: "checkmark") }
                    }
                }
            }
            Divider()
            Button("新建分支…") {
                // User can rename via run_command; quick path uses default name.
                _ = GitService.createBranch("feature/\(Int(Date().timeIntervalSince1970))", workspace: thread.workspacePath)
            }
        } label: {
            statusChipLabel(icon: "arrow.triangle.branch", text: branch)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Git 分支")
    }

    private var slashList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(slashSuggestions.prefix(8)) { item in
                Button {
                    text = item.trigger + " "
                    slashSuggestions = []
                } label: {
                    HStack {
                        Text(item.trigger).font(.system(size: 12, design: .monospaced))
                        Text(item.label).font(.system(size: 12)).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(6)
        .background(Theme.elevatedBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.cardBorder))
    }

    private func statusChipLabel(icon: String, text: String, showsChevron: Bool = true) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .medium))
            Text(text).font(.system(size: 11, weight: .medium)).lineLimit(1)
            if showsChevron {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.subtleFill.opacity(0.55), in: Capsule())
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
        if text.hasPrefix("/") && !text.contains(" ") {
            slashSuggestions = SlashCommand.suggestions(
                for: text,
                skills: SkillDiscovery.discover(
                    workspacePath: thread.workspacePath,
                    extraRoots: appState.agentSettings.skillExtraRoots
                )
            )
            mentionQuery = nil
            return
        }
        slashSuggestions = []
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

// MARK: - Composer hover controls

/// Pill-shaped gray hover for toolbar labels (permission, model picker).
private struct ComposerHoverPill<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var hovering = false

    var body: some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(hovering ? Theme.composerControlHover : Color.clear, in: Capsule())
            .contentShape(Capsule())
            .onHover { hovering = $0 }
    }
}

/// Square icon control with rounded hover (attach +).
private struct ComposerHoverIcon: View {
    let systemImage: String
    var size: CGFloat = 17
    @State private var hovering = false

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 30)
            .background(
                hovering ? Theme.composerControlHover : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onHover { hovering = $0 }
    }
}

/// Circular send / stop control with hover feedback.
private struct ComposerHoverCircleButton: View {
    let systemImage: String
    var iconSize: CGFloat
    var iconWeight: Font.Weight
    var foreground: Color
    var fill: Color
    var hoverFill: Color? = nil
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: iconSize, weight: iconWeight))
                .foregroundStyle(foreground)
                .frame(width: 32, height: 32)
                .background(activeFill, in: Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var activeFill: Color {
        if hovering { return hoverFill ?? fill.opacity(0.82) }
        return fill
    }
}

// MARK: - Access preset picker (Codex-style popover)

private struct AccessPresetPicker: View {
    @Environment(AppState.self) private var appState
    var onDismiss: () -> Void

    private var current: AccessPreset {
        AccessPreset.matching(
            permission: appState.agentSettings.permissionMode,
            approval: appState.agentSettings.approvalPolicy
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("应如何批准操作？")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.top, 4)

            VStack(spacing: 2) {
                ForEach(AccessPreset.allCases) { preset in
                    accessRow(preset)
                }
            }
        }
        .frame(width: 300)
        .padding(.vertical, 10)
        .background(Theme.elevatedBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func accessRow(_ preset: AccessPreset) -> some View {
        let selected = preset == current
        return Button {
            preset.apply(to: appState.agentSettings)
            onDismiss()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: preset.sfSymbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(preset == .fullAccess ? Theme.failure : .secondary)
                    .frame(width: 20, alignment: .center)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(preset.detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.primary)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                selected ? Theme.subtleFill : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }
}

// MARK: - Model / reasoning picker (Codex-style popover)

private enum ModelPickerPage {
    case model, reasoning
}

private struct ModelReasoningPicker: View {
    @Environment(AppState.self) private var appState
    @Binding var page: ModelPickerPage
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch page {
            case .model: modelList
            case .reasoning: reasoningList
            }
        }
        .frame(width: 260)
        .padding(.vertical, 10)
        .background(Theme.elevatedBackground)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .animation(.easeOut(duration: 0.15), value: page)
    }

    private var modelList: some View {
        VStack(alignment: .leading, spacing: 2) {
            pickerHeader("模型")
            ForEach(DeepSeekModel.allCases) { model in
                pickerRow(
                    title: model.shortDisplayName,
                    selected: model == appState.selectedModel
                ) {
                    appState.selectedModel = model
                    onDismiss()
                }
            }
            pickerDivider
            navigationRow(
                title: "推理",
                value: appState.agentSettings.reasoningEffort.label
            ) {
                page = .reasoning
            }
        }
    }

    private var reasoningList: some View {
        VStack(alignment: .leading, spacing: 2) {
            pickerHeader("推理")
            ForEach(ReasoningEffort.allCases) { effort in
                pickerRow(
                    title: effort.label,
                    selected: effort == appState.agentSettings.reasoningEffort
                ) {
                    appState.agentSettings.reasoningEffort = effort
                    onDismiss()
                }
            }
            pickerDivider
            navigationRow(
                title: "模型",
                value: appState.selectedModel.shortDisplayName
            ) {
                page = .model
            }
        }
    }

    private var pickerDivider: some View {
        Divider()
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
    }

    private func pickerHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.bottom, 6)
    }

    private func pickerRow(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                selected ? Theme.subtleFill : Color.clear,
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
    }

    private func navigationRow(title: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if let value {
                    Text(value)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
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
        tv.font = .systemFont(ofSize: 15)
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
        if tv.font?.pointSize != 15 {
            tv.font = .systemFont(ofSize: 15)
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
