import SwiftUI

// MARK: - Schedule view
// Lists scheduled agent tasks and lets the user create / edit / run them.

struct ScheduleView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ScheduledTask?
    @State private var showingEditor = false
    @State private var viewingRuns: ScheduledTask?

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 12) {
                HStack {
                    Label("自动化任务", systemImage: "clock.badge.checkmark")
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Button {
                        editing = nil
                        showingEditor = true
                    } label: {
                        Label("新建任务", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                PhoneConnectionView(compact: true)
            }
            .padding(16)
            Divider()

            if appState.scheduledTasks.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(appState.scheduledTasks) { task in
                        TaskRow(task: task,
                                lastRun: appState.runs(for: task.id).first,
                                onToggle: { toggle(task) },
                                onRun: { appState.runScheduledTask(task); dismiss() },
                                onEdit: { editing = task; showingEditor = true },
                                onHistory: { viewingRuns = task },
                                onDelete: { appState.deleteScheduledTask(task) })
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack {
                Text("任务在应用打开时运行。")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("完成") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 580, height: 520)
        .sheet(isPresented: $showingEditor) {
            TaskEditorView(existing: editing) { task in
                if appState.scheduledTasks.contains(where: { $0.id == task.id }) {
                    appState.updateScheduledTask(task)
                } else {
                    appState.addScheduledTask(task)
                }
            }
        }
        .sheet(item: $viewingRuns) { task in
            TaskRunsView(task: task)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.badge.questionmark")
                .font(.system(size: 40))
                .foregroundStyle(.tertiary)
            Text("暂无自动化任务")
                .font(.title3).fontWeight(.medium)
            Text("创建一个周期性的提示词，让智能体自动运行——每日站会、依赖检查、报告生成等。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func toggle(_ task: ScheduledTask) {
        var t = task
        t.enabled.toggle()
        appState.updateScheduledTask(t)
    }
}

// MARK: - Task row

private struct TaskRow: View {
    let task: ScheduledTask
    var lastRun: TaskRun?
    var onToggle: () -> Void
    var onRun: () -> Void
    var onEdit: () -> Void
    var onHistory: () -> Void
    var onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: task.enabled ? "clock.fill" : "clock")
                .foregroundStyle(task.enabled ? Theme.accent : .secondary)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(task.name).font(.system(size: 13, weight: .medium))
                    if let lastRun { RunStatusDot(status: lastRun.status) }
                }
                HStack(spacing: 8) {
                    Text(task.recurrence.label)
                    if let next = task.nextRun, task.enabled {
                        Text("· \(next, style: .relative)后")
                    }
                    if task.maxRetries > 0 {
                        Text("· 重试 \(task.maxRetries)×")
                    }
                    if let ws = task.workspacePath {
                        Text("· \(WorkspaceAccess.label(for: ws))")
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer()

            Button(action: onHistory) { Image(systemName: "clock.arrow.circlepath") }
                .buttonStyle(.plain).help("运行历史")
            Button(action: onRun) { Image(systemName: "play.circle") }
                .buttonStyle(.plain).help("立即运行")
            Button(action: onEdit) { Image(systemName: "pencil") }
                .buttonStyle(.plain).help("编辑")
            Toggle("", isOn: Binding(get: { task.enabled }, set: { _ in onToggle() }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button("立即运行", action: onRun)
            Button("运行历史", action: onHistory)
            Button("编辑", action: onEdit)
            Divider()
            Button("删除", role: .destructive, action: onDelete)
        }
    }
}

private struct RunStatusDot: View {
    let status: TaskRunStatus
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
            .help("上次运行：\(status.label)")
    }
    private var color: Color {
        switch status {
        case .running: return Theme.running
        case .success: return Theme.success
        case .failed:  return Theme.failure
        }
    }
}

// MARK: - Task run history

private struct TaskRunsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let task: ScheduledTask

    private var runs: [TaskRun] { appState.runs(for: task.id) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("运行历史").font(.system(size: 15, weight: .semibold))
                    Text(task.name).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Button { appState.rerunTask(task); dismiss() } label: {
                    Label("立即重跑", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.borderedProminent).controlSize(.small)
            }
            .padding(16)
            Divider()

            if runs.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "clock.badge.questionmark")
                        .font(.system(size: 34)).foregroundStyle(.tertiary)
                    Text("尚无运行记录").font(.title3).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(runs) { run in TaskRunRow(run: run) }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack {
                Button(role: .destructive) {
                    appState.deleteTaskRuns(for: task.id)
                } label: { Label("清空历史", systemImage: "trash") }
                .controlSize(.small)
                .disabled(runs.isEmpty)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 520)
    }
}

private struct TaskRunRow: View {
    let run: TaskRun
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    RunStatusDot(status: run.status)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(run.startedAt, style: .date).font(.system(size: 12, weight: .medium))
                            Text(run.startedAt, style: .time).font(.system(size: 12)).foregroundStyle(.secondary)
                            HeaderTag(text: run.trigger.label)
                        }
                        HStack(spacing: 8) {
                            Text(run.status.label).foregroundStyle(statusColor)
                            if let d = run.durationSeconds { Text("· \(d)s") }
                            if run.totalTokens > 0 { Text("· \(run.totalTokens) tok") }
                            if run.cost > 0 { Text(String(format: "· ¥%.4f", run.cost)) }
                            if !run.changedFiles.isEmpty { Text("· \(run.changedFiles.count) 个文件") }
                        }
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let error = run.error, !error.isEmpty {
                        Label(error, systemImage: "exclamationmark.triangle")
                            .font(.system(size: 11)).foregroundStyle(Theme.failure)
                    }
                    if run.attempt > 1 {
                        Text("第 \(run.attempt) 次尝试").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    if !run.changedFiles.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("改动文件").font(.system(size: 9, weight: .bold)).foregroundStyle(.tertiary)
                            ForEach(run.changedFiles, id: \.self) { f in
                                Text(f).font(Theme.mono(11)).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }
                    }
                }
                .padding(.leading, 17)
            }
        }
        .padding(.vertical, 3)
    }

    private var statusColor: Color {
        switch run.status {
        case .running: return Theme.running
        case .success: return Theme.success
        case .failed:  return Theme.failure
        }
    }
}

// MARK: - Task editor

private struct TaskEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let existing: ScheduledTask?
    var onSave: (ScheduledTask) -> Void

    @State private var name = ""
    @State private var prompt = ""
    @State private var kind: Kind = .daily
    @State private var minutes = 30
    @State private var hour = 9
    @State private var minute = 0
    @State private var weekday = 2
    @State private var workspacePath: String?
    @State private var enabled = true
    @State private var maxRetries = 0
    @State private var retryDelayMinutes = 5

    enum Kind: String, CaseIterable, Identifiable {
        case everyMinutes = "每 N 分钟"
        case hourly = "每小时"
        case daily = "每天"
        case weekly = "每周"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(existing == nil ? "新建自动化任务" : "编辑自动化任务")
                .font(.headline)
                .padding(.top, 16)

            Form {
                Section {
                    TextField("名称", text: $name)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("提示词").font(.caption).foregroundStyle(.secondary)
                        TextEditor(text: $prompt)
                            .font(.system(size: 13))
                            .frame(height: 90)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.cardBorder))
                    }
                }

                Section("调度") {
                    Picker("重复", selection: $kind) {
                        ForEach(Kind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    switch kind {
                    case .everyMinutes:
                        Stepper("每 \(minutes) 分钟", value: $minutes, in: 1...1440, step: 5)
                    case .hourly:
                        EmptyView()
                    case .daily:
                        timePickers
                    case .weekly:
                        Picker("星期", selection: $weekday) {
                            ForEach(1...7, id: \.self) { Text(Recurrence.weekdayName($0)).tag($0) }
                        }
                        timePickers
                    }
                }

                Section("工作区") {
                    HStack {
                        Text(WorkspaceAccess.label(for: workspacePath))
                            .foregroundStyle(workspacePath == nil ? .secondary : .primary)
                        Spacer()
                        if workspacePath != nil {
                            Button("清除") { workspacePath = nil }.controlSize(.small)
                        }
                        Button("选择…") {
                            if let path = WorkspaceAccess.pickFolder() { workspacePath = path }
                        }
                        .controlSize(.small)
                    }
                }

                Section("失败重试") {
                    Stepper("最多重试 \(maxRetries) 次", value: $maxRetries, in: 0...10)
                    if maxRetries > 0 {
                        Stepper("每次间隔 \(retryDelayMinutes) 分钟", value: $retryDelayMinutes, in: 1...120, step: 1)
                    }
                }

                Section {
                    Toggle("启用", isOn: $enabled)
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Button("取消") { dismiss() }
                Spacer()
                Button("保存") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty ||
                              prompt.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
        }
        .frame(width: 460, height: 560)
        .onAppear(perform: load)
    }

    private var timePickers: some View {
        HStack {
            Picker("时", selection: $hour) { ForEach(0..<24, id: \.self) { Text(String(format: "%02d", $0)).tag($0) } }
            Picker("分", selection: $minute) { ForEach(0..<60, id: \.self) { Text(String(format: "%02d", $0)).tag($0) } }
        }
    }

    private func load() {
        guard let t = existing else { return }
        name = t.name
        prompt = t.prompt
        workspacePath = t.workspacePath
        enabled = t.enabled
        maxRetries = t.maxRetries
        retryDelayMinutes = t.retryDelayMinutes
        switch t.recurrence {
        case .everyMinutes(let m): kind = .everyMinutes; minutes = m
        case .hourly: kind = .hourly
        case .daily(let h, let mn): kind = .daily; hour = h; minute = mn
        case .weekly(let wd, let h, let mn): kind = .weekly; weekday = wd; hour = h; minute = mn
        }
    }

    private func save() {
        let recurrence: Recurrence
        switch kind {
        case .everyMinutes: recurrence = .everyMinutes(minutes)
        case .hourly:       recurrence = .hourly
        case .daily:        recurrence = .daily(hour: hour, minute: minute)
        case .weekly:       recurrence = .weekly(weekday: weekday, hour: hour, minute: minute)
        }
        var task = existing ?? ScheduledTask(name: "", prompt: "", recurrence: recurrence)
        task.name = name
        task.prompt = prompt
        task.recurrence = recurrence
        task.workspacePath = workspacePath
        task.enabled = enabled
        task.maxRetries = maxRetries
        task.retryDelayMinutes = retryDelayMinutes
        onSave(task)
        dismiss()
    }
}
