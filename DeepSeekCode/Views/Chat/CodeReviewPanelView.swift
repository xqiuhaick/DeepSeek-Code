import SwiftUI

struct CodeReviewPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    var embeddedInRail: Bool = false
    var hideChrome: Bool = false
    @State private var selectedIndex = 0
    @FocusState private var focused: Bool

    private var findings: [CodeReviewFinding] { thread.reviewFindings }

    var body: some View {
        VStack(spacing: 0) {
            if embeddedInRail && !hideChrome {
                embeddedChrome
                Divider().opacity(0.5)
            }

            ScrollView {
                if findings.isEmpty {
                    emptyState
                } else {
                    reviewContent
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if embeddedInRail, !findings.isEmpty {
                Divider().opacity(0.5)
                embeddedFooter
            }
        }
        .modifier(RailPanelFrame(embeddedInRail: embeddedInRail, minWidth: 320, idealWidth: 400, maxWidth: 560))
        .background(embeddedInRail ? Theme.panelBackground : Theme.panelBackground)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true; clampSelection() }
        .onChange(of: findings.count) { clampSelection() }
        .onKeyPress(.upArrow) {
            selectedIndex = max(0, selectedIndex - 1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            selectedIndex = min(max(findings.count - 1, 0), selectedIndex + 1)
            return .handled
        }
        .onKeyPress(.return) {
            submitSelected()
            return .handled
        }
    }

    // MARK: - Embedded chrome

    private var embeddedChrome: some View {
        HStack(spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: "checkmark.seal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("代码审查")
                    .font(.system(size: 12, weight: .semibold))
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.subtleFill, in: Capsule())

            if !findings.isEmpty {
                Text("\(findings.count) 项")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            Button {
                withAnimation(.easeOut(duration: 0.18)) { appState.closeActiveRightTool() }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .help("关闭代码审查")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Theme.rightToolRailSurface)
    }

    private var embeddedFooter: some View {
        HStack(spacing: 16) {
            Spacer()
            Button("跳过") {
                withAnimation(.easeOut(duration: 0.18)) { appState.closeActiveRightTool() }
            }
            .buttonStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            Button(action: submitSelected) {
                HStack(spacing: 6) {
                    Text("提交")
                    Image(systemName: "return")
                        .font(.system(size: 11, weight: .semibold))
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.approvalPrimaryLabel)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.approvalPrimaryFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: [])
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.rightToolRailSurface.opacity(0.35))
    }

    // MARK: - Content

    private var emptyState: some View {
        VStack(spacing: 8) {
            Text("代码审查")
                .font(.system(size: 13, weight: .semibold))
            Text("使用 /review 开始审查")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .padding(20)
    }

    @ViewBuilder
    private var reviewContent: some View {
        if embeddedInRail {
            VStack(alignment: .leading, spacing: 16) {
                Text(summaryText)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.top, 14)

                if let snippet = contextSnippet, !snippet.isEmpty {
                    Text(snippet)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, 14)
                }

                VStack(spacing: 0) {
                    ForEach(Array(findings.enumerated()), id: \.element.id) { index, finding in
                        if index > 0 {
                            Divider().padding(.leading, 34)
                        }
                        ChoiceOptionRow(
                            index: index + 1,
                            text: optionLabel(for: finding),
                            isSelected: index == selectedIndex
                        ) {
                            selectedIndex = index
                        }
                    }
                }
                .padding(.horizontal, 14)

                if let detail = selectedFinding?.detail, !detail.isEmpty, detail != selectedFinding?.title {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .padding(.horizontal, 18)
                }
            }
            .padding(.bottom, 14)
        } else {
            reviewCard
        }
    }

    private var reviewCard: some View {
        ChoiceCardContainer {
            ChoiceCardPrompt(text: summaryText)

            if let snippet = contextSnippet, !snippet.isEmpty {
                ChoiceCardCodeBlock(code: snippet)
            }

            VStack(spacing: 0) {
                ForEach(Array(findings.enumerated()), id: \.element.id) { index, finding in
                    if index > 0 {
                        Divider().padding(.leading, 34)
                    }
                    ChoiceOptionRow(
                        index: index + 1,
                        text: optionLabel(for: finding),
                        isSelected: index == selectedIndex
                    ) {
                        selectedIndex = index
                    }
                }
            }

            if let detail = selectedFinding?.detail, !detail.isEmpty, detail != selectedFinding?.title {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .padding(.horizontal, 4)
            }

            ChoiceCardFooter(
                onSkip: { appState.closeActiveRightTool() },
                onSubmit: submitSelected
            )
        }
        .padding(12)
    }

    private var summaryText: String {
        let count = findings.count
        let critical = findings.filter { $0.severity == .critical }.count
        if critical > 0 {
            return "审查完成，发现 \(count) 个问题（\(critical) 个严重）。请选择要优先处理的一项："
        }
        return "审查完成，发现 \(count) 个问题。请选择要优先处理的一项："
    }

    private var selectedFinding: CodeReviewFinding? {
        guard findings.indices.contains(selectedIndex) else { return nil }
        return findings[selectedIndex]
    }

    private var contextSnippet: String? {
        if let finding = selectedFinding, let file = finding.file {
            if let line = finding.line {
                return "\(file):\(line)"
            }
            return file
        }
        if let ws = thread.workspacePath,
           let diff = GitService.diffUncommitted(workspace: ws),
           !diff.isEmpty {
            let lines = diff.components(separatedBy: "\n").prefix(6)
            return lines.joined(separator: "\n")
        }
        return nil
    }

    private func optionLabel(for finding: CodeReviewFinding) -> String {
        var parts: [String] = [finding.severity.label, finding.title]
        if let file = finding.file {
            parts.append("(\((file as NSString).lastPathComponent))")
        }
        return parts.joined(separator: " · ")
    }

    private func submitSelected() {
        guard let finding = selectedFinding else { return }
        var prompt = "请修复以下代码审查问题：\n[\(finding.severity.label)] \(finding.title)"
        if !finding.detail.isEmpty { prompt += "\n\(finding.detail)" }
        if let file = finding.file { prompt += "\n文件：\(file)" }
        if let line = finding.line { prompt += ":\(line)" }
        appState.sendMessage(prompt, in: thread)
        withAnimation(.easeOut(duration: 0.18)) { appState.closeActiveRightTool() }
    }

    private func clampSelection() {
        if findings.isEmpty {
            selectedIndex = 0
        } else {
            selectedIndex = min(selectedIndex, findings.count - 1)
        }
    }
}

// MARK: - Codex-style choice card (numbered options + skip / submit)

struct ChoiceCardContainer<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.elevatedBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }
}

struct ChoiceCardPrompt: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
    }
}

struct ChoiceCardCodeBlock: View {
    let code: String

    var body: some View {
        Text(code)
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct ChoiceOptionRow: View {
    let index: Int
    let text: String
    let isSelected: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Text("\(index).")
                    .font(.system(size: 14))
                    .foregroundStyle(.tertiary)
                    .frame(width: 22, alignment: .trailing)

                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if isSelected {
                    VStack(spacing: 0) {
                        Image(systemName: "chevron.up")
                        Image(systemName: "chevron.down")
                    }
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(rowBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var rowBackground: Color {
        if isSelected { return Theme.subtleFill }
        if hovering { return Theme.subtleFill.opacity(0.65) }
        return .clear
    }
}

struct ChoiceCardFooter: View {
    var skipLabel: String = "跳过"
    var submitLabel: String = "提交"
    var onSkip: () -> Void
    var onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Spacer()
            Button(skipLabel, action: onSkip)
                .buttonStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Button(action: onSubmit) {
                HStack(spacing: 6) {
                    Text(submitLabel)
                    Image(systemName: "return")
                        .font(.system(size: 11, weight: .semibold))
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.approvalPrimaryLabel)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(Theme.approvalPrimaryFill, in: Capsule())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: [])
        }
        .padding(.top, 4)
    }
}
