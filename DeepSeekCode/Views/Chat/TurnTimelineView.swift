import SwiftUI

struct TurnTimelineView: View {
    let turns: [Turn]
    let isStreaming: Bool
    let thread: ChatThread

    var body: some View {
        // Non-lazy VStack: the ScrollViewReader needs exact heights for every turn so
        // that scrollTo("bottom") lands precisely. A LazyVStack only *estimates* the
        // height of off-screen turns, which made the auto-scroll overshoot into empty
        // space (blank viewport, scrollbar pinned near the bottom).
        VStack(alignment: .leading, spacing: 22) {
            if turns.isEmpty {
                EmptyView()
            } else {
                ForEach(Array(turns.enumerated()), id: \.element.id) { index, turn in
                    TurnSectionView(
                        turn: turn,
                        isLatest: index == turns.count - 1,
                        isStreaming: isStreaming,
                        thread: thread
                    )
                }
            }
        }
    }
}

// A turn renders flat (no "Turn N" box), Codex-style: the user's message is a gray
// bubble on the right; consecutive intermediate work (reasoning + tool calls) collapses
// behind a single gray summary line that shimmers while running; the final answer reads
// straight on the canvas. Work groups and answer text stay in chronological order.
private struct TurnSectionView: View {
    @Environment(AppState.self) private var appState
    let turn: Turn
    let isLatest: Bool
    let isStreaming: Bool
    let thread: ChatThread

    private var live: Bool { isLatest && isStreaming }

    private enum Segment: Identifiable {
        case block(TurnBlock)
        case work([TurnBlock])

        var id: String {
            switch self {
            case .block(let b):     return "b-\(b.id)"
            case .work(let blocks): return "w-\(blocks.first?.id.uuidString ?? "")"
            }
        }
    }

    /// Walk the turn's blocks in order, grouping consecutive work steps while keeping
    /// user and answer text inline where they occur.
    private var segments: [Segment] {
        var result: [Segment] = []
        var work: [TurnBlock] = []
        func flush() {
            guard !work.isEmpty else { return }
            // A run that is only reasoning (no tool / approval / event) renders inline
            // as its own status line. Wrapping it in a work-group would print the
            // group's "已处理 X 秒" summary *and* the reasoning block's identical
            // status line — reading as a duplicate.
            if work.contains(where: { $0.kind != .reasoning }) {
                result.append(.work(work))
            } else {
                for b in work { result.append(.block(b)) }
            }
            work = []
        }

        for block in turn.blocks {
            // Reasoning trace is hidden unless the user opts in (Settings → 界面).
            if block.kind == .reasoning, !appState.agentSettings.showReasoning { continue }
            switch block.kind {
            case .reasoning, .tool, .approval, .event:
                work.append(block)
            case .user:
                flush(); result.append(.block(block))
            case .assistant:
                if block.text.isEmpty && !live { continue }   // skip empty tool-only step
                flush(); result.append(.block(block))
            }
        }
        flush()
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(segments) { segment in
                switch segment {
                case .block(let block):
                    TurnBlockView(block: block, isLiveTurn: live, turnEndedAt: turn.endedAt, thread: thread)
                case .work(let blocks):
                    WorkGroupView(blocks: blocks, live: live,
                                  turnStartedAt: turn.startedAt, turnEndedAt: turn.endedAt, thread: thread)
                }
            }
        }
    }
}

// A collapsible group of consecutive work steps. Collapsed: one gray summary line
// ("已探索 2 个文件 · 已运行 1 条命令") that shimmers while running. Expanded (or live):
// each step as its own single line.
private struct WorkGroupView: View {
    let blocks: [TurnBlock]
    let live: Bool
    let turnStartedAt: Date
    let turnEndedAt: Date?
    let thread: ChatThread
    @State private var expanded = false

    private var show: Bool { expanded || live }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    ShimmerLabel(text: summaryText, font: .system(size: 14, weight: .medium), active: live)
                    Image(systemName: show ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !show {
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 1)
                    .padding(.top, 2)
            }

            if show {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(blocks) { block in
                        TurnBlockView(block: block, isLiveTurn: live, turnEndedAt: turnEndedAt, thread: thread)
                    }
                }
                .padding(.leading, 2)
                .transition(.opacity)
            }
        }
    }

    // Aggregated, Codex-style summary of what the group did.
    private var summaryText: String {
        if live { return "处理中" }
        var explored = 0, edited = 0, ran = 0, planned = 0
        for block in blocks {
            switch block.toolCall?.kind {
            case .readFile, .listDir, .grep: explored += 1
            case .editFile, .writeFile:      edited += 1
            case .runCommand:                ran += 1
            case .updatePlan:                planned += 1
            default:                         break
            }
        }
        var parts: [String] = []
        if explored > 0 { parts.append("已探索 \(explored) 个文件") }
        if edited > 0   { parts.append("已编辑 \(edited) 个文件") }
        if ran > 0      { parts.append("已运行 \(ran) 条命令") }
        if planned > 0  { parts.append("已更新计划") }
        parts.append("已处理 \(elapsedText)")
        return parts.joined(separator: " · ")
    }

    /// Total wall-clock time the turn took, shown once it has finished.
    private var elapsedText: String {
        let end = turnEndedAt ?? blocks.last?.timestamp ?? turnStartedAt
        let seconds = max(1, Int(end.timeIntervalSince(turnStartedAt).rounded()))
        if seconds < 60 { return "\(seconds) 秒" }
        let m = seconds / 60, s = seconds % 60
        return s == 0 ? "\(m) 分钟" : "\(m) 分 \(s) 秒"
    }
}

private struct TurnBlockView: View {
    @Environment(AppState.self) private var appState
    let block: TurnBlock
    let isLiveTurn: Bool
    let turnEndedAt: Date?
    let thread: ChatThread
    @State private var reasoningExpanded = false
    @State private var toolExpanded = false

    /// The live tool invocation backing this block (for approval buttons + live state).
    private var liveInvocation: ToolInvocation? {
        guard let mid = block.messageID else { return nil }
        return thread.messages.first(where: { $0.id == mid })?.invocation
    }

    private var isAwaitingApproval: Bool {
        block.toolStatus == .awaitingApproval || liveInvocation?.status == .awaitingApproval
    }

    var body: some View {
        switch block.kind {
        case .user:
            userBubble
        case .assistant:
            assistantBubble
        case .reasoning:
            reasoningBubble
        case .tool:
            if isAwaitingApproval {
                ApprovalCardView(block: block, invocation: liveInvocation)
            } else {
                toolLine
            }
        case .approval:
            ApprovalCardView(block: block, invocation: liveInvocation)
        case .event:
            eventCard
        }
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: 64)
            VStack(alignment: .trailing, spacing: 4) {
                Text(block.text)
                    .font(.system(size: 14))
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .foregroundStyle(.primary)
                    .background(Color.primary.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
                Text(timeString(block.timestamp))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .padding(.trailing, 2)
            }
        }
    }

    private var assistantBubble: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                if block.text.isEmpty && isLiveTurn {
                    EmptyView()
                } else {
                    // Flat, box-less assistant text (Codex style): the reply reads
                    // straight on the canvas, only the user message is enclosed.
                    MarkdownTextView(text: block.text, isStreaming: isLiveTurn && block.text.isEmpty)
                        .textSelection(.enabled)
                        .padding(.vertical, 2)
                }
            }
            Spacer(minLength: 0)
        }
    }

    // Reasoning reads as a status line plus body text while live or expanded.
    private var reasoningBubble: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { reasoningExpanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    ShimmerLabel(text: reasoningStatusText,
                                 font: .system(size: 14, weight: .medium),
                                 active: isLiveTurn)
                    Image(systemName: reasoningExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if reasoningExpanded || isLiveTurn {
                Text(block.text)
                    .font(.system(size: 14))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var reasoningStatusText: String {
        if isLiveTurn { return "正在思考" }
        let end = turnEndedAt ?? block.timestamp
        let seconds = max(1, Int(end.timeIntervalSince(block.timestamp).rounded()))
        return "已处理 \(seconds) 秒"
    }

    // Tool calls read as a single gray line, exactly like reasoning: a small icon,
    // a shimmering verb while running ("正在编辑…"), and a static gray summary when
    // done ("已编辑 App.swift"). Tap to expand the command / output / diff.
    private var toolLine: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { toolExpanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    ShimmerLabel(text: toolLineText,
                                 font: .system(size: 14, weight: .medium),
                                 active: isToolRunning,
                                 baseColor: toolLineColor)
                    if toolHasBody {
                        Image(systemName: toolExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.muted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if toolExpanded, toolHasBody {
                toolBody
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var isToolRunning: Bool { isLiveTurn && block.isStreaming }

    private var toolLineColor: Color {
        if isToolRunning { return Theme.muted }
        if let summary = block.summary?.lowercased(),
           summary.contains("fail") || summary.contains("denied") || summary.contains("失败") || summary.contains("拒绝") {
            return Theme.failure
        }
        return Theme.muted
    }

    private var fileName: String? {
        guard let path = block.toolCall?.string("path"), !path.isEmpty else { return nil }
        return (path as NSString).lastPathComponent
    }

    private var toolLineText: String {
        let kind = block.toolCall?.kind
        if isToolRunning {
            switch kind {
            case .editFile:   return "正在编辑\(targetSuffix)"
            case .writeFile:  return "正在写入\(targetSuffix)"
            case .readFile:   return "正在读取\(targetSuffix)"
            case .listDir:    return "正在读取目录"
            case .grep:       return "正在搜索"
            case .runCommand: return "正在运行命令"
            case .updatePlan: return "正在更新计划"
            case nil:         return "正在执行"
            }
        }
        switch kind {
        case .editFile:   return "已编辑\(targetSuffix)"
        case .writeFile:  return "已写入\(targetSuffix)"
        case .readFile:   return "已读取\(targetSuffix)"
        case .listDir:    return "已读取目录"
        case .grep:       return summaryOr("已搜索")
        case .runCommand: return summaryOr("已运行命令")
        case .updatePlan: return "已更新计划"
        case nil:         return block.summary ?? block.title ?? "工具调用"
        }
    }

    private var targetSuffix: String {
        if let name = fileName { return " \(name)" }
        return "文件"
    }

    private func summaryOr(_ fallback: String) -> String {
        if let s = block.summary, !s.isEmpty { return s }
        return fallback
    }

    @ViewBuilder
    private var toolBody: some View {
        let kind = block.toolCall?.kind
        if let diff = block.diffText, !diff.isEmpty, kind == .writeFile || kind == .editFile {
            DiffSummaryView(diffText: diff)
        } else if isRunCommand {
            RunCommandResultView(command: commandText, output: toolOutput,
                                 exitCode: exitCode, durationMs: durationMs)
        } else if kind == .grep, let matches = block.grepMatches, !matches.isEmpty {
            GrepResultView(matches: matches, workspace: thread.workspacePath)
        } else if kind == .readFile || kind == .listDir {
            ReadResultView(resolvedPath: block.resolvedPath, displayPath: displayPath,
                           snippet: block.detail ?? block.text)
        } else if let diff = block.diffText, !diff.isEmpty {
            DiffSummaryView(diffText: diff)
        } else if let detail = block.detail, !detail.isEmpty {
            CodeBlockView(language: "", code: detail)
        } else if !block.text.isEmpty {
            CodeBlockView(language: "", code: block.text)
        }
    }

    private var isRunCommand: Bool { block.toolCall?.kind == .runCommand }

    private var commandText: String? { block.toolCall?.string("command") }

    private var exitCode: Int32? { block.metadata?["exit"].flatMap { Int32($0) } }
    private var durationMs: Int? { block.metadata?["ms"].flatMap { Int($0) } }

    private var displayPath: String? {
        if let p = block.toolCall?.string("path"), !p.isEmpty { return p }
        if let abs = block.resolvedPath { return (abs as NSString).lastPathComponent }
        return nil
    }

    /// Combined stdout/stderr for a run_command, without the leading `$ cmd` echo.
    private var toolOutput: String? {
        if let detail = block.detail, !detail.isEmpty { return detail }
        return block.text.isEmpty ? nil : block.text
    }

    private var toolHasBody: Bool {
        let kind = block.toolCall?.kind
        if let d = block.diffText, !d.isEmpty { return true }
        if isRunCommand { return commandText?.isEmpty == false || toolOutput?.isEmpty == false }
        if kind == .grep, let m = block.grepMatches, !m.isEmpty { return true }
        if kind == .readFile || kind == .listDir { return block.resolvedPath != nil || block.detail?.isEmpty == false }
        if let d = block.detail, !d.isEmpty { return true }
        return !block.text.isEmpty
    }

    private var approvalCard: some View {
        HStack(alignment: .top, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Theme.running.opacity(0.12))
                Image(systemName: "hand.raised")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.running)
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 5) {
                Text(block.title ?? "Approval")
                    .font(.system(size: 12, weight: .semibold))
                if !block.text.isEmpty {
                    Text(block.text)
                        .font(Theme.mono(11))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            Spacer()
            StatusPill(text: "待批准", color: Theme.running)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Theme.elevatedBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.rCard)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }

    private var eventCard: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
            Text(block.title ?? "Event")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.muted)
        }
    }

    private func timeString(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
}

// MARK: - Shimmer label
// A gray text label with a soft light highlight sweeping across it while `active`.
// When inactive it renders as flat gray text — matching the thinking/editing states.
private struct ShimmerLabel: View {
    let text: String
    var font: Font = .system(size: 11, weight: .medium)
    var active: Bool
    var baseColor: Color = Theme.muted

    @State private var phase: CGFloat = 0

    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(baseColor)
            .overlay {
                if active {
                    GeometryReader { geo in
                        LinearGradient(
                            colors: [.clear, Color.primary.opacity(0.85), .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: geo.size.width * 0.55)
                        .offset(x: -geo.size.width * 0.8 + phase * (geo.size.width * 1.6))
                    }
                    // Mask the whole sweep area with the full glyph shape so the highlight
                    // tracks the text exactly. Masking the offset gradient slice instead
                    // (the previous approach) shifted the highlight off the letters.
                    .mask(Text(text).font(font))
                    .allowsHitTesting(false)
                }
            }
            .onAppear { if active { startAnimating() } }
            .onChange(of: active) { _, now in
                if now { startAnimating() }
            }
    }

    private func startAnimating() {
        phase = 0
        withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) {
            phase = 1
        }
    }
}

private struct DiffSummaryView: View {
    let diffText: String

    private enum Kind { case add, remove, context }
    private struct Row { let kind: Kind; let text: String }

    private var rows: [Row] {
        diffText.components(separatedBy: "\n").map { raw in
            if raw.hasPrefix("+ ") { return Row(kind: .add, text: String(raw.dropFirst(2))) }
            if raw.hasPrefix("- ") { return Row(kind: .remove, text: String(raw.dropFirst(2))) }
            if raw.hasPrefix("  ") { return Row(kind: .context, text: String(raw.dropFirst(2))) }
            return Row(kind: .context, text: raw)
        }
    }

    private var counts: (add: Int, remove: Int) {
        var add = 0, remove = 0
        for row in rows {
            if row.kind == .add { add += 1 }
            if row.kind == .remove { remove += 1 }
        }
        return (add, remove)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                HeaderTag(text: "+\(counts.add)")
                HeaderTag(text: "-\(counts.remove)")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.prefix(400).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 0) {
                            Text(symbol(row.kind))
                                .frame(width: 14, alignment: .center)
                            Text(row.text.isEmpty ? " " : row.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(Theme.mono(11))
                        .foregroundStyle(color(row.kind))
                        .textSelection(.enabled)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(background(row.kind))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func symbol(_ kind: Kind) -> String {
        switch kind {
        case .add: return "+"
        case .remove: return "-"
        case .context: return " "
        }
    }
    private func color(_ kind: Kind) -> Color {
        switch kind {
        case .add: return Theme.diffAdd
        case .remove: return Theme.diffRemove
        case .context: return .secondary
        }
    }
    private func background(_ kind: Kind) -> Color {
        switch kind {
        case .add: return Theme.diffAddBg
        case .remove: return Theme.diffRemoveBg
        case .context: return .clear
        }
    }
}
