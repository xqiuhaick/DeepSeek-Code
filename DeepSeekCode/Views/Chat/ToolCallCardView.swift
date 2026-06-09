import SwiftUI

// MARK: - Tool call card
// Claude Code-style card: icon + verb + target, a status pill, and a body that
// collapses to a single summary line. Expands with animation; streams live output
// for running commands.

struct ToolCallCardView: View {
    @Environment(AppState.self) private var appState
    @Bindable var invocation: ToolInvocation

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                header

                if invocation.status == .awaitingApproval {
                    approvalBar
                }

                if invocation.status == .running && !invocation.liveOutput.isEmpty {
                    Divider().opacity(0.55)
                    liveOutputView
                }

                if invocation.expanded, invocation.status != .running {
                    Divider().opacity(0.55)
                    expandedBody
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: 0.2), value: invocation.expanded)
        .animation(.easeOut(duration: 0.2), value: invocation.status)
    }

    // MARK: Header

    private var header: some View {
        Button {
            withAnimation(.easeOut(duration: 0.2)) { invocation.expanded.toggle() }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                iconBadge

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(invocation.verb)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)

                        if let kind = invocation.kind {
                            HeaderTag(text: kind.rawValue.replacingOccurrences(of: "_", with: " "))
                        }
                    }

                    Text(invocation.title)
                        .font(Theme.mono(12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 6) {
                    statusPill
                    Image(systemName: invocation.expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var iconBadge: some View {
        let iconColor: Color
        let bg: Color
        switch invocation.status {
        case .pending:
            iconColor = Theme.pending
            bg = Theme.subtleFill
        case .awaitingApproval:
            iconColor = Theme.running
            bg = Theme.running.opacity(0.12)
        case .running:
            iconColor = Theme.running
            bg = Theme.running.opacity(0.10)
        case .success:
            iconColor = Theme.success
            bg = Theme.success.opacity(0.10)
        case .failed, .denied:
            iconColor = Theme.failure
            bg = Theme.failure.opacity(0.10)
        }

        return ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(bg)
            Image(systemName: invocation.kind?.sfSymbol ?? "wrench.and.screwdriver")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(iconColor)
        }
        .frame(width: 34, height: 34)
    }

    @ViewBuilder
    private var statusPill: some View {
        switch invocation.status {
        case .pending:
            StatusPill(text: "排队", color: Theme.pending, systemImage: "clock")
        case .awaitingApproval:
            StatusPill(text: "待批准", color: Theme.running, systemImage: "exclamationmark")
        case .running:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small).scaleEffect(0.7)
                StatusPill(text: "运行中", color: Theme.running)
            }
        case .success:
            StatusPill(text: invocation.result?.summary ?? "完成", color: Theme.success, systemImage: "checkmark")
        case .failed:
            StatusPill(text: invocation.result?.summary ?? "失败", color: Theme.failure, systemImage: "xmark")
        case .denied:
            StatusPill(text: "已拒绝", color: Theme.failure, systemImage: "hand.raised")
        }
    }

    // MARK: Approval

    private var approvalBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().opacity(0.55)
            if let preview = argumentPreview {
                Text(preview)
                    .font(Theme.mono(11))
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                Button("批准") { appState.respond(to: invocation, decision: .approve) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: [])
                Button("始终允许") { appState.respond(to: invocation, decision: .approveAlways) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Button("拒绝") { appState.respond(to: invocation, decision: .deny) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }

    // MARK: Live output (running command)

    private var liveOutputView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(String(invocation.liveOutput.suffix(4000)))
                    .font(Theme.mono(11))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .id("live-end")
            }
            .frame(height: 150)
            .padding(12)
            .onChange(of: invocation.liveOutput) {
                proxy.scrollTo("live-end", anchor: .bottom)
            }
        }
    }

    // MARK: Expanded body

    @ViewBuilder
    private var expandedBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let preview = argumentPreview, invocation.status != .awaitingApproval {
                labelled("参数", mono: preview)
            }
            if let diff = invocation.result?.diffText, !diff.isEmpty {
                DiffView(diffText: diff)
            } else if let detail = invocation.result?.detail, !detail.isEmpty {
                labelled("输出", mono: String(detail.prefix(4000)))
            }
        }
        .padding(12)
    }

    private func labelled(_ title: String, mono text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.tertiary)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(Theme.mono(11))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var argumentPreview: String? {
        switch invocation.kind {
        case .runCommand: return invocation.call.string("command").map { "$ \($0)" }
        case .writeFile:  return invocation.call.string("content").map { String($0.prefix(600)) }
        case .editFile:
            let old = invocation.call.string("old_string") ?? ""
            let new = invocation.call.string("new_string") ?? ""
            return "- \(old.prefix(200))\n+ \(new.prefix(200))"
        case .grep:       return invocation.call.string("pattern").map { "/\($0)/" }
        default:
            let args = invocation.call.arguments
            return args == "{}" ? nil : args
        }
    }
}

// MARK: - Diff view

struct DiffView: View {
    let diffText: String

    private var lines: [DiffLine] {
        diffText.components(separatedBy: "\n").map { raw in
            if raw.hasPrefix("+ ") { return DiffLine(kind: .add, text: String(raw.dropFirst(2))) }
            if raw.hasPrefix("- ") { return DiffLine(kind: .remove, text: String(raw.dropFirst(2))) }
            if raw.hasPrefix("  ") { return DiffLine(kind: .context, text: String(raw.dropFirst(2))) }
            return DiffLine(kind: .context, text: raw)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("差异")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.tertiary)
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(lines.prefix(400)) { line in
                        HStack(spacing: 0) {
                            Text(symbol(line.kind))
                                .frame(width: 14, alignment: .center)
                            Text(line.text.isEmpty ? " " : line.text)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(Theme.mono(11))
                        .foregroundStyle(color(line.kind))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(background(line.kind))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func symbol(_ kind: DiffLine.Kind) -> String {
        switch kind {
        case .add: return "+"
        case .remove: return "-"
        case .context: return " "
        }
    }
    private func color(_ kind: DiffLine.Kind) -> Color {
        switch kind {
        case .add: return Theme.diffAdd
        case .remove: return Theme.diffRemove
        case .context: return .secondary
        }
    }
    private func background(_ kind: DiffLine.Kind) -> Color {
        switch kind {
        case .add: return Theme.diffAddBg
        case .remove: return Theme.diffRemoveBg
        case .context: return .clear
        }
    }
}
