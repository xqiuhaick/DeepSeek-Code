import SwiftUI
import AppKit

// MARK: - Risk badge

struct RiskBadge: View {
    let risk: RiskLevel
    var body: some View {
        StatusPill(text: risk.label, color: color, systemImage: symbol)
    }
    private var color: Color {
        switch risk {
        case .low:    return Theme.success
        case .medium: return Theme.running
        case .high:   return Theme.failure
        }
    }
    private var symbol: String {
        switch risk {
        case .low:    return "checkmark.shield"
        case .medium: return "exclamationmark.shield"
        case .high:   return "exclamationmark.triangle.fill"
        }
    }
}

// MARK: - Approval card (Codex choice-card style)
// Numbered options + skip / submit — matches inline Codex approval UI.

private struct ApprovalChoice: Identifiable {
    let id: ApprovalDecision
    let label: String
    var decision: ApprovalDecision { id }
}

struct ApprovalCardView: View {
    @Environment(AppState.self) private var appState
    let block: TurnBlock
    let invocation: ToolInvocation?

    @State private var selectedIndex = 0
    @FocusState private var focused: Bool

    private var info: ToolApprovalInfo? { ToolApprovalInfo.fromMetadata(block.metadata) }
    private var kind: ToolKind? { block.toolCall?.kind }

    private var choices: [ApprovalChoice] {
        [
            ApprovalChoice(id: .approve, label: "是"),
            ApprovalChoice(id: .approveAlways, label: alwaysAllowOptionLabel),
            ApprovalChoice(id: .deny, label: "否，请告知 Agent 如何调整"),
        ]
    }

    var body: some View {
        ChoiceCardContainer {
            ChoiceCardPrompt(text: promptText)

            if let code = primarySnippet, !code.isEmpty {
                ChoiceCardCodeBlock(code: code)
            }

            VStack(spacing: 0) {
                ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
                    if index > 0 {
                        Divider().padding(.leading, 34)
                    }
                    ChoiceOptionRow(
                        index: index + 1,
                        text: choice.label,
                        isSelected: index == selectedIndex
                    ) {
                        selectedIndex = index
                    }
                }
            }

            ChoiceCardFooter(
                onSkip: { respond(.deny) },
                onSubmit: { respond(choices[selectedIndex].decision) }
            )
        }
        .frame(maxWidth: 680, alignment: .leading)
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onAppear { focused = true }
        .disabled(invocation == nil)
        .onKeyPress(.upArrow) {
            selectedIndex = max(0, selectedIndex - 1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            selectedIndex = min(choices.count - 1, selectedIndex + 1)
            return .handled
        }
        .onKeyPress(.return) {
            guard invocation != nil else { return .ignored }
            respond(choices[selectedIndex].decision)
            return .handled
        }
    }

    private var promptText: String {
        let trimmed = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        switch kind {
        case .runCommand:
            return "是否允许 Agent 运行以下命令？"
        case .writeFile:
            return "是否允许 Agent 写入以下文件？"
        case .editFile:
            return "是否允许 Agent 编辑以下文件？"
        case .computerUse:
            return "是否允许 Agent 操控本机？"
        case .webFetch, .webSearch:
            return "是否允许 Agent 访问网络？"
        default:
            return "是否允许 Agent 执行此操作？"
        }
    }

    private var primarySnippet: String? {
        if kind == .runCommand, let cmd = block.toolCall?.string("command") {
            return cmd
        }
        if let target = info?.targetPath ?? block.toolCall?.string("path") {
            return target
        }
        if let preview = block.diffText, !preview.isEmpty {
            return String(preview.prefix(1200))
        }
        return info?.commandText
    }

    private var alwaysAllowOptionLabel: String {
        if kind == .runCommand, let cmd = block.toolCall?.string("command"), !cmd.isEmpty {
            let prefix = String(cmd.prefix(48))
            let suffix = cmd.count > 48 ? "…" : ""
            return "是，且对于以后以 `\(prefix)\(suffix)` 开头的命令不再询问"
        }
        return "是，且对于此类操作不再询问"
    }

    private func respond(_ decision: ApprovalDecision) {
        guard let invocation else { return }
        appState.respond(to: invocation, decision: decision)
    }
}

// MARK: - Small labelled info row

struct InfoRow: View {
    let label: String
    var value: String? = nil
    var mono: Bool = false
    var valueView: AnyView? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 64, alignment: .leading)
            if let valueView {
                valueView
            } else if let value {
                Text(value)
                    .font(mono ? Theme.mono(11) : .system(size: 12))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(2).truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - run_command result

struct RunCommandResultView: View {
    let command: String?
    let output: String?
    let exitCode: Int32?
    let durationMs: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let exitCode {
                    StatusPill(text: "exit \(exitCode)",
                               color: exitCode == 0 ? Theme.success : Theme.failure,
                               systemImage: exitCode == 0 ? "checkmark" : "xmark")
                }
                if let durationMs {
                    Label(durationLabel(durationMs), systemImage: "clock")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                Spacer()
            }
            if let command, !command.isEmpty {
                CodeBlockView(language: "bash", code: command)
            }
            if let output, !output.isEmpty {
                CommandOutputView(text: output, isError: (exitCode ?? 0) != 0)
            }
        }
    }

    private func durationLabel(_ ms: Int) -> String {
        if ms < 1000 { return "\(ms)ms" }
        return String(format: "%.1fs", Double(ms) / 1000)
    }
}

/// Output panel: highlights error-ish lines, auto-collapses long output, keeps a copy button.
struct CommandOutputView: View {
    let text: String
    var isError: Bool = false
    @State private var expanded = false
    @State private var copied = false

    private var lines: [Substring] { text.split(separator: "\n", omittingEmptySubsequences: false) }
    private var isLong: Bool { lines.count > 18 }
    private var shown: ArraySlice<Substring> {
        (expanded || !isLong) ? lines[...] : lines.prefix(18)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("输出").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help("复制输出")
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Theme.codeSurface)

            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                        Text(line.isEmpty ? " " : String(line))
                            .font(Theme.mono(11))
                            .foregroundStyle(lineColor(String(line)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .background(isErrorLine(String(line)) ? Theme.diffRemoveBg : .clear)
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.codeSurface)

            if isLong {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
                } label: {
                    Text(expanded ? "收起" : "展开全部（\(lines.count) 行）")
                        .font(.system(size: 11)).foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .background(Theme.codeSurface)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.codeBorder, lineWidth: 1))
    }

    private func isErrorLine(_ line: String) -> Bool {
        let l = line.lowercased()
        return l.contains("error") || l.contains("fatal") || l.contains("exception")
            || l.contains("traceback") || l.contains(" failed") || l.hasPrefix("error")
    }
    private func lineColor(_ line: String) -> Color {
        isErrorLine(line) ? Theme.diffRemove : Theme.codeText
    }
}

// MARK: - grep result (clickable match list)

struct GrepResultView: View {
    @Environment(AppState.self) private var appState
    let matches: [GrepMatch]
    let workspace: String?
    @State private var expanded = false

    private var shown: [GrepMatch] { expanded ? matches : Array(matches.prefix(20)) }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(shown) { match in
                Button {
                    appState.openWorkspaceRelative(match.path, workspace: workspace)
                } label: {
                    HStack(spacing: 8) {
                        Text("\(match.path):\(match.line)")
                            .font(Theme.mono(11)).foregroundStyle(Theme.accent)
                            .lineLimit(1).truncationMode(.middle)
                            .layoutPriority(1)
                        Text(match.text)
                            .font(Theme.mono(11)).foregroundStyle(.secondary)
                            .lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("打开 \(match.path)")
            }
            if matches.count > 20 {
                Button(expanded ? "收起" : "显示全部 \(matches.count) 条匹配") {
                    withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11)).foregroundStyle(Theme.accent)
                .padding(.horizontal, 8).padding(.top, 2)
            }
        }
    }
}

// MARK: - read_file / list_dir result (path + snippet, openable)

struct ReadResultView: View {
    @Environment(AppState.self) private var appState
    let resolvedPath: String?
    let displayPath: String?
    let snippet: String?
    var workspacePath: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let displayPath {
                Button(action: previewInApp) {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text").font(.system(size: 11))
                        Text(displayPath).font(Theme.mono(11)).lineLimit(1).truncationMode(.middle)
                        Spacer()
                    }
                    .foregroundStyle(Theme.accent)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canPreview)
            }
            if let snippet, !snippet.isEmpty {
                Button(action: previewInApp) {
                    CodeBlockView(language: "", code: String(snippet.prefix(2000)))
                }
                .buttonStyle(.plain)
                .disabled(!canPreview)
            }
        }
    }

    private var canPreview: Bool {
        resolvedPath != nil || displayPath != nil
    }

    private func previewInApp() {
        if let abs = resolvedPath {
            appState.previewWorkspaceFile(abs, workspace: workspacePath, revealFileTree: false)
        } else if let displayPath {
            appState.previewWorkspaceFile(displayPath, workspace: workspacePath, revealFileTree: false)
        }
    }
}
