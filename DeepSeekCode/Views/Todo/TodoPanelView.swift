import SwiftUI

// MARK: - Plan / Tasks panel
// Soft secondary surface, low contrast. The agent edits it via update_plan; the
// user can add, cycle, and delete items by hand.

struct TodoPanelView: View {
    @Environment(AppState.self) private var appState
    @Bindable var thread: ChatThread
    var embeddedInGoal: Bool = false
    @State private var newItem = ""
    @FocusState private var addFocused: Bool

    private var done: Int { thread.todos.filter { $0.status == .completed }.count }

    private var agentRepliedWithoutPlan: Bool {
        thread.messages.contains { $0.role == .assistant && !$0.content.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header

            if thread.todos.isEmpty {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(thread.todos) { item in
                            TodoRow(item: item) { appState.deleteTodo(item, from: thread) }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .scrollContentBackground(.hidden)
            }

            addBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(embeddedInGoal ? Theme.panelBackground : Theme.sheetBackground)
    }

    private var header: some View {
        HStack {
            Label("计划", systemImage: "checklist")
                .font(.system(size: embeddedInGoal ? 12 : 14, weight: .semibold))
                .foregroundStyle(embeddedInGoal ? .secondary : .primary)
            Spacer()
            if !thread.todos.isEmpty {
                Text("\(done)/\(thread.todos.count)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: embeddedInGoal ? 36 : 50)
        .padding(.horizontal, embeddedInGoal ? 12 : 16)
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "checklist")
                .font(.system(size: 24))
                .foregroundStyle(.quaternary)
            Text("暂无任务")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            if agentRepliedWithoutPlan {
                Text("模型已在对话中回复，但未写入任务列表。\n发送「把计划写入面板」或手动添加。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            } else {
                Text("智能体工作时会自动填充，\n你也可以在下方手动添加。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var addBar: some View {
        HStack(spacing: 8) {
            TextField("添加任务…", text: $newItem)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($addFocused)
                .onSubmit(add)
            Button(action: add) {
                Image(systemName: "arrow.up.circle.fill")
                    .foregroundStyle(newItem.isEmpty ? Color.secondary.opacity(0.4) : Theme.accent)
            }
            .buttonStyle(.plain)
            .disabled(newItem.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Theme.elevatedBackground, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Theme.hairline, lineWidth: 1))
        .padding(12)
    }

    private func add() {
        appState.addTodo(newItem, to: thread)
        newItem = ""
        addFocused = true
    }
}

// MARK: - Todo row

private struct TodoRow: View {
    @Bindable var item: TodoItem
    var onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Button { item.cycle() } label: {
                Image(systemName: item.status.sfSymbol)
                    .font(.system(size: 15))
                    .foregroundStyle(color)
            }
            .buttonStyle(.plain)

            Text(item.title)
                .font(.system(size: 13))
                .strikethrough(item.status == .completed, color: .secondary)
                .foregroundStyle(item.status == .completed ? .secondary : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if hovering {
                Button(action: onDelete) {
                    Image(systemName: "xmark").font(.system(size: 9)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(item.status == .inProgress ? Theme.accent.opacity(0.07) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8))
        .onHover { hovering = $0 }
    }

    private var color: Color {
        switch item.status {
        case .pending:    return .secondary
        case .inProgress: return Theme.running
        case .completed:  return Theme.success
        }
    }
}
