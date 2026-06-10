import SwiftUI

// MARK: - Schedule view
// Lists scheduled agent tasks and lets the user create / edit / run them.

struct ScheduleView: View {
    @Environment(AppState.self) private var appState
    @State private var editing: ScheduledTask?
    @State private var showingEditor = false
    @State private var viewingRuns: ScheduledTask?

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()

            if appState.scheduledTasks.isEmpty {
                emptyState
            } else {
                List {
                    ForEach(appState.scheduledTasks) { task in
                        TaskRow(task: task,
                                lastRun: appState.runs(for: task.id).first,
                                onToggle: { toggle(task) },
                                onRun: {
                                    appState.runScheduledTask(task)
                                    appState.navigateBack()
                                },
                                onEdit: { editing = task; showingEditor = true },
                                onHistory: { viewingRuns = task },
                                onDelete: { appState.deleteScheduledTask(task) })
                    }
                }
                .listStyle(.inset)
            }

            Divider()
            HStack {
                Toggle("后台守护进程", isOn: Binding(
                    get: { appState.agentSettings.backgroundScheduleEnabled },
                    set: { enabled in
                        appState.agentSettings.backgroundScheduleEnabled = enabled
                        if enabled {
                            let secret = UserDefaults.standard.string(forKey: "ds_scheduleSecret") ?? UUID().uuidString
                            UserDefaults.standard.set(secret, forKey: "ds_scheduleSecret")
                            try? BackgroundScheduleService.install(secret: secret)
                        } else {
                            BackgroundScheduleService.uninstall()
                        }
                    }
                ))
                .toggleStyle(.switch)
                .controlSize(.mini)
                Text(BackgroundScheduleService.isInstalled ? "LaunchAgent 已安装" : "应用打开时运行")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                Spacer()
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.appBackground)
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

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("自动化")
                    .font(.system(size: 28, weight: .semibold))
                Text("按计划或按需运行聊天。")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                editing = nil
                showingEditor = true
            } label: {
                Label("新建任务", systemImage: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Theme.subtleFill, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .padding(.bottom, 16)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "clock")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.tertiary)
            Text("创建首个自动化")
                .font(.title3).fontWeight(.medium)
            Text("创建一个周期性的提示词，让智能体自动运行——每日站会、依赖检查、报告生成等。")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            HStack(spacing: 10) {
                quickStartButton("每日简报") { createQuickTask(name: "每日简报", prompt: "总结今天的工作进展和待办事项。") }
                quickStartButton("每周回顾") { createQuickTask(name: "每周回顾", prompt: "回顾本周完成的工作、遇到的问题和下周计划。") }
                quickStartButton("项目监控") { createQuickTask(name: "项目监控", prompt: "检查项目的构建状态、依赖更新和待修复问题。") }
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func quickStartButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Theme.subtleFill, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func createQuickTask(name: String, prompt: String) {
        let task = ScheduledTask(name: name, prompt: prompt, recurrence: .daily(hour: 9, minute: 0))
        appState.addScheduledTask(task)
        editing = task
        showingEditor = true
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
    @State private var atDate = Date()
    @State private var workspacePath: String?
    @State private var enabled = true
    @State private var maxRetries = 0
    @State private var retryDelayMinutes = 5

    enum Kind: String, CaseIterable, Identifiable {
        case everyMinutes = "每 N 分钟"
        case hourly = "每小时"
        case daily = "每天"
        case weekly = "每周"
        case at = "一次性"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(existing == nil ? "新建自动化任务" : "编辑自动化任务")
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    editorCard(title: "基本信息") {
                        themedField("名称", text: $name)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("提示词")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextEditor(text: $prompt)
                                .font(.system(size: 13))
                                .scrollContentBackground(.hidden)
                                .frame(height: 90)
                                .padding(8)
                                .background(Theme.sidebarBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(Theme.hairline, lineWidth: 1)
                                )
                        }
                    }

                    editorCard(title: "调度") {
                        menuPickerRow(label: "重复", selection: $kind, items: Kind.allCases) { $0.rawValue }
                        switch kind {
                        case .everyMinutes:
                            stepperRow(label: "间隔", value: $minutes, range: 1...1440, step: 5, suffix: "分钟")
                        case .hourly:
                            EmptyView()
                        case .daily:
                            timePickers
                        case .weekly:
                            menuPickerRow(label: "星期", selection: $weekday, items: Array(1...7)) { Recurrence.weekdayName($0) }
                            timePickers
                        case .at:
                            DatePicker("执行时间", selection: $atDate)
                                .datePickerStyle(.compact)
                                .labelsHidden()
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }

                    editorCard(title: "工作区") {
                        HStack(spacing: 8) {
                            Text(WorkspaceAccess.label(for: workspacePath))
                                .font(.system(size: 13))
                                .foregroundStyle(workspacePath == nil ? .secondary : .primary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            if workspacePath != nil {
                                Button("清除") { workspacePath = nil }
                                    .buttonStyle(ApprovalSecondaryButtonStyle())
                            }
                            Button("选择…") {
                                if let path = WorkspaceAccess.pickFolder() { workspacePath = path }
                            }
                            .buttonStyle(ApprovalSecondaryButtonStyle())
                        }
                    }

                    editorCard(title: "失败重试") {
                        stepperRow(label: "最多重试", value: $maxRetries, range: 0...10, suffix: "次")
                        if maxRetries > 0 {
                            stepperRow(label: "每次间隔", value: $retryDelayMinutes, range: 1...120, suffix: "分钟")
                        }
                    }

                    editorCard {
                        Toggle("启用", isOn: $enabled)
                            .toggleStyle(.switch)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }

            Divider().opacity(0.5)

            HStack(spacing: 10) {
                Button("取消") { dismiss() }
                    .buttonStyle(ApprovalSecondaryButtonStyle())
                Spacer(minLength: 8)
                Button("保存") { save() }
                    .buttonStyle(ApprovalPrimaryButtonStyle())
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty ||
                              prompt.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Theme.sheetBackground)
        }
        .frame(width: 460, height: 560)
        .background(Theme.appBackground)
        .onAppear(perform: load)
    }

    private func editorCard<Content: View>(title: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }

    private func themedField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Theme.sidebarBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
    }

    private func menuPickerRow<Value: Hashable>(
        label: String,
        selection: Binding<Value>,
        items: [Value],
        title: @escaping (Value) -> String
    ) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 8)
            Picker(label, selection: selection) {
                ForEach(items, id: \.self) { item in
                    Text(title(item)).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.sidebarBackground, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Theme.hairline, lineWidth: 1)
            )
        }
    }

    private func stepperRow(
        label: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        step: Int = 1,
        suffix: String
    ) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 8)
            Text("\(value.wrappedValue) \(suffix)")
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
        }
    }

    private var timePickers: some View {
        HStack(spacing: 10) {
            menuPickerRow(label: "时", selection: $hour, items: Array(0..<24)) { String(format: "%02d", $0) }
            menuPickerRow(label: "分", selection: $minute, items: Array(0..<60)) { String(format: "%02d", $0) }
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
        case .at(let date): kind = .at; atDate = date
        }
    }

    private func save() {
        let recurrence: Recurrence
        switch kind {
        case .everyMinutes: recurrence = .everyMinutes(minutes)
        case .hourly:       recurrence = .hourly
        case .daily:        recurrence = .daily(hour: hour, minute: minute)
        case .weekly:       recurrence = .weekly(weekday: weekday, hour: hour, minute: minute)
        case .at:           recurrence = .at(atDate)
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
