import SwiftUI

struct MessageRowView: View {
    @Environment(AppState.self) private var appState
    @Bindable var message: ChatMessage

    var body: some View {
        switch message.role {
        case .user:
            userRow
        case .tool:
            if let invocation = message.invocation {
                HStack {
                    ToolCallCardView(invocation: invocation)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
            }
        case .assistant:
            assistantRow
        case .system:
            EmptyView()
        }
    }

    // MARK: User

    private var userRow: some View {
        HStack(alignment: .top, spacing: 12) {
            Spacer(minLength: 56)
            VStack(alignment: .trailing, spacing: 8) {
                if !message.images.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(message.images) { img in
                            if let data = Data(base64Encoded: img.base64), let nsImage = NSImage(data: data) {
                                Image(nsImage: nsImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 132, height: 96)
                                    .clipShape(RoundedRectangle(cornerRadius: 12))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .stroke(.white.opacity(0.10), lineWidth: 1)
                                    )
                            }
                        }
                    }
                }
                if !message.content.isEmpty {
                    Text(message.content)
                        .font(.system(size: 14))
                        .lineSpacing(5)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .foregroundStyle(.primary)
                        .background(Theme.userBubbleFill, in: RoundedRectangle(cornerRadius: 16))
                        .contextMenu {
                            Button("复制") { copy(message.content) }
                        }
                }
            }
        }
        .padding(.horizontal, 16)
    }

    // MARK: Assistant

    @ViewBuilder
    private var assistantRow: some View {
        // An assistant message that only issued tool calls carries no prose — skip it.
        // When reasoning is hidden, a reasoning-only message counts as "no prose" too.
        if message.content.isEmpty && !message.isStreaming
            && (message.reasoning == nil || !appState.agentSettings.showReasoning) {
            EmptyView()
        } else {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                        Text("DeepSeek")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        if message.isStreaming {
                            StatusPill(text: "运行中", color: Theme.running)
                        }
                    }

                    if appState.agentSettings.showReasoning,
                       let reasoning = message.reasoning, !reasoning.isEmpty {
                        ReasoningView(text: reasoning, isStreaming: message.isStreaming && message.content.isEmpty)
                    }

                    if message.content.isEmpty && message.isStreaming {
                        TypingDots()
                    } else if !message.content.isEmpty {
                        MarkdownTextView(text: message.content, isStreaming: message.isStreaming)
                            .textSelection(.enabled)
                            .padding(.vertical, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
        }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

// MARK: - Reasoning (R1)

private struct ReasoningView: View {
    let text: String
    let isStreaming: Bool
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                expanded.toggle()
            } label: {
            HStack(spacing: 5) {
                Image(systemName: "brain")
                    .font(.system(size: 10))
                Text(isStreaming ? "正在思考" : "推理过程")
                    .font(.system(size: 11, weight: .medium))
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(Theme.muted)
        }
        .buttonStyle(.plain)

            if expanded {
                Text(text)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
                    .textSelection(.enabled)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: 10))
            }
        }
    }
}

// MARK: - Typing indicator

struct TypingDots: View {
    @State private var phase = false
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(Theme.muted)
                    .frame(width: 6, height: 6)
                    .opacity(phase ? 0.3 : 0.8)
                    .animation(.easeInOut(duration: 0.6).repeatForever().delay(Double(i) * 0.2), value: phase)
            }
        }
        .padding(.vertical, 4)
        .onAppear { phase = true }
    }
}
