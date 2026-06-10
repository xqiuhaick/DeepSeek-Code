import SwiftUI

struct TurnTimelineView: View {
    let turns: [Turn]
    let isStreaming: Bool
    let thread: ChatThread

    var body: some View {
        // Historical turns are lazy so long threads don't re-layout off-screen content
        // on every streamed token. The active turn stays eager for accurate scroll height.
        VStack(alignment: .leading, spacing: 22) {
            if turns.isEmpty {
                EmptyView()
            } else if turns.count == 1, let turn = turns.first {
                TurnSectionView(
                    turn: turn,
                    isLatest: true,
                    isStreaming: isStreaming,
                    thread: thread
                )
                .id(turn.id)
            } else {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(Array(turns.dropLast().enumerated()), id: \.element.id) { _, turn in
                        TurnSectionView(
                            turn: turn,
                            isLatest: false,
                            isStreaming: false,
                            thread: thread
                        )
                    }
                }
                if let last = turns.last {
                    TurnSectionView(
                        turn: last,
                        isLatest: true,
                        isStreaming: isStreaming,
                        thread: thread
                    )
                    .id(last.id)
                }
            }
        }
    }
}

// A turn renders flat (no "Turn N" box), Codex-style: the user's message is a gray
// bubble on the right; processing status ("处理中" / "已处理 X 秒") sits directly
// under the user message; assistant replies follow below in order.
private struct TurnSectionView: View {
    @Environment(AppState.self) private var appState
    let turn: Turn
    let isLatest: Bool
    let isStreaming: Bool
    let thread: ChatThread

    private var live: Bool { isLatest && isStreaming }

    /// Plan mode: once update_plan populated the right-hand panel, hide the duplicate in chat.
    private var planShownInPanel: Bool {
        guard thread.mode == .plan, !thread.todos.isEmpty else { return false }
        return turn.blocks.contains { $0.kind == .tool && $0.toolCall?.kind == .updatePlan }
    }

    private var workBlocks: [TurnBlock] {
        turn.blocks.filter { block in
            if block.kind == .reasoning, !appState.agentSettings.showReasoning { return false }
            if planShownInPanel, block.kind == .tool, block.toolCall?.kind == .updatePlan { return false }
            switch block.kind {
            case .reasoning, .tool, .approval, .event: return true
            default: return false
            }
        }
    }

    private var userBlocks: [TurnBlock] {
        turn.blocks.filter { $0.kind == .user }
    }

    private var assistantBlocks: [TurnBlock] {
        guard !planShownInPanel else { return [] }
        return turn.blocks.filter { block in
            guard block.kind == .assistant else { return false }
            if block.text.isEmpty, !live { return false }
            return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(userBlocks) { block in
                TurnBlockView(block: block, isLiveTurn: live, thread: thread)
            }

            processingStatusView

            ForEach(assistantBlocks) { block in
                TurnBlockView(block: block, isLiveTurn: live, thread: thread)
            }
        }
    }

    @ViewBuilder
    private var processingStatusView: some View {
        if live {
            if workBlocks.isEmpty {
                LiveProcessingHeader()
            } else {
                WorkGroupView(blocks: workBlocks, live: true, thread: thread)
            }
        } else if let endedAt = turn.endedAt {
            TurnElapsedSummaryView(
                startedAt: turn.startedAt,
                endedAt: endedAt,
                workBlocks: workBlocks,
                thread: thread
            )
        }
    }
}

/// Shown at the top of a live turn before any tool / reasoning steps arrive.
private struct LiveProcessingHeader: View {
    var body: some View {
        HStack(spacing: 5) {
            ShimmerLabel(text: "处理中", font: .system(size: 14, weight: .medium), active: true)
                .equatable()
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(Theme.muted)
        }
    }
}

// Consecutive read_file / list_dir calls collapse to one line that updates in place while live.
private enum WorkDisplayItem: Identifiable {
    case single(TurnBlock)
    case readGroup([TurnBlock])
    case listDirGroup([TurnBlock])

    var id: String {
        switch self {
        case .single(let block): return block.id.uuidString
        case .readGroup(let blocks): return "reads-\(blocks.first!.id.uuidString)"
        case .listDirGroup(let blocks): return "listdirs-\(blocks.first!.id.uuidString)"
        }
    }
}

private func displayWorkItems(from blocks: [TurnBlock]) -> [WorkDisplayItem] {
    var items: [WorkDisplayItem] = []
    var index = blocks.startIndex
    while index < blocks.endIndex {
        let block = blocks[index]
        if block.kind == .tool, block.toolCall?.kind == .readFile {
            var group = [block]
            index = blocks.index(after: index)
            while index < blocks.endIndex,
                  blocks[index].kind == .tool,
                  blocks[index].toolCall?.kind == .readFile {
                group.append(blocks[index])
                index = blocks.index(after: index)
            }
            items.append(.readGroup(group))
        } else if block.kind == .tool, block.toolCall?.kind == .listDir {
            var group = [block]
            index = blocks.index(after: index)
            while index < blocks.endIndex,
                  blocks[index].kind == .tool,
                  blocks[index].toolCall?.kind == .listDir {
                group.append(blocks[index])
                index = blocks.index(after: index)
            }
            items.append(.listDirGroup(group))
        } else {
            items.append(.single(block))
            index = blocks.index(after: index)
        }
    }
    return items
}

@ViewBuilder
private func workDisplayItemView(_ item: WorkDisplayItem, live: Bool, thread: ChatThread) -> some View {
    switch item {
    case .single(let block):
        TurnBlockView(block: block, isLiveTurn: live, thread: thread)
    case .readGroup(let blocks):
        CollapsedReadFilesLineView(blocks: blocks, isLive: live, thread: thread)
    case .listDirGroup(let blocks):
        CollapsedListDirLineView(blocks: blocks, isLive: live, thread: thread)
    }
}

// Live-only: streams thinking / tool / edit steps while the turn is running.
// When the turn finishes, the whole group is hidden and folded into TurnElapsedSummaryView.
private struct WorkGroupView: View {
    let blocks: [TurnBlock]
    let live: Bool
    let thread: ChatThread

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                ShimmerLabel(text: "处理中", font: .system(size: 14, weight: .medium), active: live)
                    .equatable()
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.muted)
            }

            VStack(alignment: .leading, spacing: 10) {
                ForEach(displayWorkItems(from: blocks)) { item in
                    workDisplayItemView(item, live: live, thread: thread)
                }
            }
            .padding(.leading, 2)
        }
    }
}

// Collapsed summary for a finished turn; tap to replay thinking / tool / edit steps.
private struct TurnElapsedSummaryView: View {
    let startedAt: Date
    let endedAt: Date
    let workBlocks: [TurnBlock]
    let thread: ChatThread
    @State private var expanded = false

    private var canExpand: Bool { !workBlocks.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if canExpand {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
                } label: {
                    elapsedHeader
                }
                .buttonStyle(.plain)

                if expanded {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(displayWorkItems(from: workBlocks)) { item in
                            workDisplayItemView(item, live: false, thread: thread)
                        }
                    }
                    .padding(.leading, 2)
                    .transition(.opacity)
                }
            } else {
                elapsedHeader
            }

            if !expanded {
                Rectangle()
                    .fill(Theme.hairline)
                    .frame(height: 1)
                    .padding(.top, 2)
            }
        }
    }

    private var elapsedHeader: some View {
        HStack(spacing: 5) {
            Text("已处理 \(elapsedText)")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.muted)
            if canExpand {
                Image(systemName: expanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var elapsedText: String {
        let seconds = max(1, Int(endedAt.timeIntervalSince(startedAt).rounded()))
        if seconds < 60 { return "\(seconds) 秒" }
        let m = seconds / 60, s = seconds % 60
        return s == 0 ? "\(m) 分钟" : "\(m) 分 \(s) 秒"
    }
}

private struct CollapsedReadFilesLineView: View {
    let blocks: [TurnBlock]
    let isLive: Bool
    let thread: ChatThread
    @State private var expanded = false

    private var lastBlock: TurnBlock { blocks[blocks.count - 1] }
    private var isRunning: Bool { isLive && blocks.contains { $0.isStreaming } }

    private var lineText: String {
        let count = blocks.count
        if isRunning, let name = fileName(lastBlock) {
            return "正在读取 \(name)"
        }
        if count == 1, let name = fileName(lastBlock) {
            return "已读取 \(name)"
        }
        return "已读取 \(count) 个文件"
    }

    private var canExpand: Bool {
        blocks.count > 1 || hasReadBody(lastBlock)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                guard canExpand else { return }
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    ShimmerLabel(text: lineText,
                                 font: .system(size: 14, weight: .medium),
                                 active: isRunning,
                                 baseColor: Theme.muted)
                        .equatable()
                    if canExpand {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.muted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                if blocks.count == 1, hasReadBody(lastBlock) {
                    readBody(for: lastBlock)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 10))
                } else if blocks.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(blocks) { block in
                            Text(fileName(block) ?? "文件")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.leading, 2)
                }
            }
        }
    }

    private func fileName(_ block: TurnBlock) -> String? {
        guard let path = block.toolCall?.string("path"), !path.isEmpty else { return nil }
        return (path as NSString).lastPathComponent
    }

    private func hasReadBody(_ block: TurnBlock) -> Bool {
        block.resolvedPath != nil || block.detail?.isEmpty == false
    }

    @ViewBuilder
    private func readBody(for block: TurnBlock) -> some View {
        if block.resolvedPath != nil || block.detail?.isEmpty == false {
            ReadResultView(
                resolvedPath: block.resolvedPath,
                displayPath: displayPath(for: block),
                snippet: block.detail ?? block.text,
                workspacePath: thread.workspacePath
            )
        }
    }

    private func displayPath(for block: TurnBlock) -> String? {
        if let p = block.toolCall?.string("path"), !p.isEmpty { return p }
        if let abs = block.resolvedPath { return (abs as NSString).lastPathComponent }
        return nil
    }
}

private struct CollapsedListDirLineView: View {
    let blocks: [TurnBlock]
    let isLive: Bool
    let thread: ChatThread
    @State private var expanded = false

    private var lastBlock: TurnBlock { blocks[blocks.count - 1] }
    private var isRunning: Bool { isLive && blocks.contains { $0.isStreaming } }

    private var lineText: String {
        let count = blocks.count
        if isRunning {
            if let name = dirLabel(lastBlock) {
                return "正在读取 \(name)"
            }
            return "正在读取目录"
        }
        if count == 1, let name = dirLabel(lastBlock) {
            return "已读取 \(name)"
        }
        return "已读取 \(count) 个目录"
    }

    private var canExpand: Bool {
        blocks.count > 1 || hasListBody(lastBlock)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                guard canExpand else { return }
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    ShimmerLabel(text: lineText,
                                 font: .system(size: 14, weight: .medium),
                                 active: isRunning,
                                 baseColor: Theme.muted)
                        .equatable()
                    if canExpand {
                        Image(systemName: expanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.muted)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                if blocks.count == 1, hasListBody(lastBlock) {
                    listBody(for: lastBlock)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 10))
                } else if blocks.count > 1 {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(blocks) { block in
                            Text(dirLabel(block) ?? "目录")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.leading, 2)
                }
            }
        }
    }

    private func dirLabel(_ block: TurnBlock) -> String? {
        if let path = block.toolCall?.string("path"), !path.isEmpty {
            return (path as NSString).lastPathComponent
        }
        if let abs = block.resolvedPath {
            return (abs as NSString).lastPathComponent
        }
        return nil
    }

    private func hasListBody(_ block: TurnBlock) -> Bool {
        block.resolvedPath != nil || block.detail?.isEmpty == false
    }

    @ViewBuilder
    private func listBody(for block: TurnBlock) -> some View {
        if hasListBody(block) {
            ReadResultView(
                resolvedPath: block.resolvedPath,
                displayPath: displayPath(for: block),
                snippet: block.detail ?? block.text,
                workspacePath: thread.workspacePath
            )
        }
    }

    private func displayPath(for block: TurnBlock) -> String? {
        if let p = block.toolCall?.string("path"), !p.isEmpty { return p }
        if let abs = block.resolvedPath { return (abs as NSString).lastPathComponent }
        return nil
    }
}

private struct TurnBlockView: View {
    @Environment(AppState.self) private var appState
    let block: TurnBlock
    let isLiveTurn: Bool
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
                    .background(Theme.userBubbleFill, in: RoundedRectangle(cornerRadius: 16))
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
                    MarkdownTextView(text: block.text, isStreaming: isLiveTurn && block.isStreaming)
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
                        .equatable()
                    Image(systemName: reasoningExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Theme.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if reasoningExpanded || isLiveTurn {
                if isLiveTurn {
                    StreamingPlainTextView(text: block.text, fontSize: 14, lineSpacing: 4)
                } else {
                    Text(block.text)
                        .font(.system(size: 14))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private var reasoningStatusText: String {
        if isLiveTurn { return "正在思考" }
        return "思考过程"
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
                        .equatable()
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
            case .grep:        return "正在搜索"
            case .runCommand:  return "正在运行命令"
            case .computerUse: return "正在操控电脑"
            case .updatePlan:  return "正在更新计划"
            case .webFetch:    return "正在抓取网页"
            case .webSearch:   return "正在搜索网络"
            case nil:         return "正在执行"
            }
        }
        switch kind {
        case .editFile:   return "已编辑\(targetSuffix)"
        case .writeFile:  return "已写入\(targetSuffix)"
        case .readFile:   return "已读取\(targetSuffix)"
        case .listDir:    return "已读取目录"
        case .grep:        return summaryOr("已搜索")
        case .runCommand:  return summaryOr("已运行命令")
        case .computerUse: return summaryOr("已操控电脑")
        case .updatePlan:  return "已更新计划"
        case .webFetch:    return summaryOr("已抓取网页")
        case .webSearch:   return summaryOr("已搜索网络")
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
                           snippet: block.detail ?? block.text,
                           workspacePath: thread.workspacePath)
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

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private func timeString(_ date: Date) -> String {
        Self.timeFormatter.string(from: date)
    }
}

// MARK: - Shimmer label
// Gray label with a soft highlight sweeping left → right while `active`.
// The highlight enters off the left edge and exits off the right; the loop reset
// happens off-screen so there is no visible reverse or snap.
private struct ShimmerLabel: View, Equatable {
    let text: String
    var font: Font = .system(size: 11, weight: .medium)
    var active: Bool
    var baseColor: Color = Theme.muted

    private let cycleDuration: TimeInterval = 1.15
    private let highlight = Color.primary.opacity(0.88)
    private let band: CGFloat = 0.22

    nonisolated static func == (lhs: ShimmerLabel, rhs: ShimmerLabel) -> Bool {
        lhs.text == rhs.text && lhs.active == rhs.active
    }

    var body: some View {
        if active {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
                let phase = CGFloat(
                    context.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: cycleDuration) / cycleDuration
                )
                Text(text)
                    .font(font)
                    .foregroundStyle(shimmerGradient(phase: phase))
            }
        } else {
            Text(text)
                .font(font)
                .foregroundStyle(baseColor)
        }
    }

    private func shimmerGradient(phase: CGFloat) -> LinearGradient {
        // Travel from -band (off left) to 1+band (off right) — never clamp stops.
        let span = 1 + band * 2
        let center = -band + phase * span
        return LinearGradient(
            stops: [
                .init(color: baseColor, location: center - band),
                .init(color: highlight, location: center),
                .init(color: baseColor, location: center + band)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }
}

private struct DiffSummaryView: View {
    let diffText: String

    private enum Kind { case add, remove, context }
    private struct Row { let kind: Kind; let text: String }

    @State private var rows: [Row] = []

    private var counts: (add: Int, remove: Int) {
        var add = 0, remove = 0
        for row in rows {
            if row.kind == .add { add += 1 }
            if row.kind == .remove { remove += 1 }
        }
        return (add, remove)
    }

    private static func parseRows(_ diffText: String) -> [Row] {
        diffText.components(separatedBy: "\n").map { raw in
            if raw.hasPrefix("+ ") { return Row(kind: .add, text: String(raw.dropFirst(2))) }
            if raw.hasPrefix("- ") { return Row(kind: .remove, text: String(raw.dropFirst(2))) }
            if raw.hasPrefix("  ") { return Row(kind: .context, text: String(raw.dropFirst(2))) }
            return Row(kind: .context, text: raw)
        }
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
        .onAppear { rows = Self.parseRows(diffText) }
        .onChange(of: diffText) { rows = Self.parseRows(diffText) }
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
