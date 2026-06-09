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

// MARK: - Approval card (Codex-style)
// Rich, interactive approval surface shown inline in the timeline while a tool waits
// for the user. Shows working dir, risk, new-vs-overwrite, workspace escape, and a
// pre-execution diff preview, with allow-once / always-allow / deny.

struct ApprovalCardView: View {
    @Environment(AppState.self) private var appState
    let block: TurnBlock
    let invocation: ToolInvocation?

    private var info: ToolApprovalInfo? { ToolApprovalInfo.fromMetadata(block.metadata) }
    private var kind: ToolKind? { block.toolCall?.kind }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            details
            if let preview = block.diffText, !preview.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("预览 diff").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                    DiffView(diffText: preview)
                }
            }
            buttons
        }
        .padding(14)
        .background(Theme.elevatedBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.rCard)
                .stroke(borderColor, lineWidth: 1)
        )
        .frame(maxWidth: 680, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Theme.running.opacity(0.14))
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.running)
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("需要批准").font(.system(size: 13, weight: .semibold))
                Text(verb).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            if let info { RiskBadge(risk: info.risk) }
        }
    }

    @ViewBuilder
    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            if kind == .runCommand, let cmd = block.toolCall?.string("command") {
                CodeBlockView(language: "bash", code: cmd)
            }
            if let info {
                if let target = info.targetPath {
                    InfoRow(label: "文件", value: target, mono: true)
                }
                if let cwd = info.workingDirectory {
                    InfoRow(label: "工作目录", value: cwd, mono: true)
                }
                if kind == .writeFile || kind == .editFile {
                    InfoRow(label: "操作", valueView: AnyView(
                        HeaderTag(text: info.isOverwrite ? "覆盖已有文件" : "新建文件")))
                }
                InfoRow(label: "修改文件", valueView: AnyView(
                    Text(info.modifiesFiles ? "是" : "否")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(info.modifiesFiles ? Theme.running : .secondary)))
                if info.escapesWorkspace {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11)).foregroundStyle(Theme.failure)
                        Text("路径超出工作区")
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.failure)
                    }
                }
                if !info.riskReasons.isEmpty {
                    Text(info.riskReasons.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button("允许一次") { respond(.approve) }
                .buttonStyle(.borderedProminent).controlSize(.small)
                .keyboardShortcut(.return, modifiers: [])
            Button(alwaysAllowLabel) { respond(.approveAlways) }
                .buttonStyle(.bordered).controlSize(.small)
            Button("拒绝") { respond(.deny) }
                .buttonStyle(.bordered).controlSize(.small)
            Spacer()
        }
        .disabled(invocation == nil)
    }

    private var alwaysAllowLabel: String {
        kind == .runCommand ? "始终允许命令" : "始终允许此类"
    }

    private func respond(_ decision: ApprovalDecision) {
        guard let invocation else { return }
        appState.respond(to: invocation, decision: decision)
    }

    private var verb: String {
        switch kind {
        case .runCommand: return "运行命令"
        case .writeFile:  return "写入文件"
        case .editFile:   return "编辑文件"
        case .readFile:   return "读取文件"
        case .listDir:    return "列出目录"
        case .grep:       return "搜索"
        case .updatePlan: return "更新计划"
        case nil:         return block.title ?? "工具调用"
        }
    }

    private var borderColor: Color { Theme.running.opacity(0.45) }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let displayPath {
                Button {
                    if let abs = resolvedPath { appState.openFile(abs) }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text").font(.system(size: 11))
                        Text(displayPath).font(Theme.mono(11)).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "arrow.up.forward.app").font(.system(size: 10))
                        Spacer()
                    }
                    .foregroundStyle(Theme.accent)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(resolvedPath == nil)
            }
            if let snippet, !snippet.isEmpty {
                CodeBlockView(language: "", code: String(snippet.prefix(2000)))
            }
        }
    }
}
