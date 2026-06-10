import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @AppStorage("ds_colorScheme") private var colorScheme = "system"
    @State private var selection: SettingsCategory = .general

    var body: some View {
        HStack(spacing: 0) {
            categoryPane
                .frame(width: 300)
            PanelDivider()
            detailPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.appBackground)
    }

    private var categoryPane: some View {
        VStack(spacing: 0) {
            if !appState.showSidebar {
                HStack {
                    TrafficLightButtons()
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 4)
            }

            Button {
                appState.navigateBack()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 14, weight: .regular))
                        .frame(width: 18)
                        .foregroundStyle(.secondary)
                    Text("返回应用")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .frame(height: 26)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    categorySection(title: "常用", items: primaryItems)
                    categorySection(title: "界面", items: appearanceItems)
                    categorySection(title: "高级", items: advancedItems)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
            }
            .scrollContentBackground(.hidden)
        }
        .background(Theme.sheetBackground)
    }

    private var detailPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                sectionHeader

                switch selection {
                case .general:
                    generalContent
                case .usage:
                    usageContent
                case .appearance:
                    appearanceContent
                case .model:
                    modelContent
                case .advanced:
                    advancedContent
                case .archive:
                    archiveContent
                }
            }
            .frame(maxWidth: 860, alignment: .leading)
            .padding(.horizontal, 46)
            .padding(.vertical, 42)
        }
        .scrollContentBackground(.hidden)
    }

    private var sectionHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(selection.title)
                .font(.system(size: 22, weight: .semibold))
            Text(selection.subtitle)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .padding(.bottom, 10)
    }

    private var generalContent: some View {
        Group {
            settingsCard(title: "会话") {
                settingsValueRow(label: "当前对话", value: appState.selectedThread?.title ?? "未选择")
                dividerRow
                settingsValueRow(label: "工作区", value: WorkspaceAccess.label(for: appState.selectedThread?.workspacePath))
            }

            settingsCard(title: "权限与批准") {
                settingsPickerRow(
                    label: "权限",
                    detail: appState.agentSettings.permissionMode.detail,
                    selection: Binding(
                        get: { appState.agentSettings.permissionMode },
                        set: { appState.agentSettings.permissionMode = $0 }
                    ),
                    items: PermissionMode.allCases
                ) { mode in
                    Text(mode.label).tag(mode)
                }

                dividerRow

                settingsPickerRow(
                    label: "批准",
                    detail: appState.agentSettings.approvalPolicy.detail,
                    selection: Binding(
                        get: { appState.agentSettings.approvalPolicy },
                        set: { appState.agentSettings.approvalPolicy = $0 }
                    ),
                    items: ApprovalPolicy.allCases
                ) { policy in
                    Text(policy.label).tag(policy)
                }
            }
        }
    }

    private var appearanceContent: some View {
        Group {
            settingsCard(title: "主题") {
                settingsPickerRow(
                    label: "外观模式",
                    detail: "切换浅色、深色或跟随系统。",
                    selection: $colorScheme,
                    items: ["system", "light", "dark"]
                ) { item in
                    Text(colorSchemeLabel(item)).tag(item)
                }
            }

            settingsCard(title: "聊天显示") {
                Toggle(isOn: Binding(
                    get: { appState.agentSettings.showReasoning },
                    set: { appState.agentSettings.showReasoning = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("显示模型思考过程")
                            .font(.system(size: 13, weight: .medium))
                        Text("开启后在回答上方展示推理模型(Pro)的思考过程。默认隐藏。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
            }

            settingsCard(title: "界面风格") {
                settingsValueRow(label: "强调色", value: "中性墨色（跟随系统）")
                dividerRow
                settingsValueRow(label: "面板样式", value: "原生不透明")
                dividerRow
                settingsValueRow(label: "圆角", value: "紧凑")
            }
        }
    }

    private var usageContent: some View {
        UsageView(embedded: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var modelContent: some View {
        Group {
            settingsCard(title: "模型") {
                settingsPickerRow(
                    label: "默认模型",
                    detail: appState.selectedModel.description,
                    selection: Binding(
                        get: { appState.selectedModel },
                        set: { appState.selectedModel = $0 }
                    ),
                    items: DeepSeekModel.allCases
                ) { model in
                    Text(model.displayName).tag(model)
                }
            }

            settingsCard(title: "API") {
                settingsFieldRow(
                    label: "API Key",
                    detail: "用于请求 DeepSeek API，安全存储在系统钥匙串中。",
                    text: Binding(
                        get: { appState.apiKey },
                        set: { appState.apiKey = $0 }
                    ),
                    placeholder: "sk-..."
                )

                dividerRow

                settingsFieldRow(
                    label: "Base URL",
                    detail: "默认为官方接口地址。",
                    text: Binding(
                        get: { appState.agentSettings.baseURL },
                        set: { appState.agentSettings.baseURL = $0 }
                    ),
                    placeholder: "https://api.deepseek.com"
                )
            }
        }
    }

    private var archiveContent: some View {
        settingsCard(title: "归档对话") {
            ArchiveSettingsPanel()
        }
    }

    private var advancedContent: some View {
        Group {
            settingsCard(title: "生成参数") {
                stepperRow(
                    label: "Max Steps",
                    detail: "单轮 agent 最多执行的步骤数。",
                    value: Binding(
                        get: { appState.agentSettings.maxSteps },
                        set: { appState.agentSettings.maxSteps = max(1, $0) }
                    ),
                    range: 1...200
                )

                dividerRow

                stepperRow(
                    label: "Max Tokens",
                    detail: "每次请求允许的最大输出。",
                    value: Binding(
                        get: { appState.agentSettings.maxTokens },
                        set: { appState.agentSettings.maxTokens = max(256, $0) }
                    ),
                    range: 256...32768,
                    step: 256
                )

                dividerRow

                stepperRow(
                    label: "命令超时 (秒)",
                    detail: "单条 run_command 的最长执行时间；超时将被终止。0 表示不限制。",
                    value: Binding(
                        get: { Int(appState.agentSettings.commandTimeout) },
                        set: { appState.agentSettings.commandTimeout = TimeInterval(max(0, $0)) }
                    ),
                    range: 0...600,
                    step: 10
                )
            }

            settingsCard(title: "Computer Use (OpenClaw)") {
                Toggle("启用 computer_use 工具", isOn: Binding(
                    get: { appState.agentSettings.computerUseEnabled },
                    set: { appState.agentSettings.computerUseEnabled = $0 }
                ))
                .toggleStyle(.switch)

                dividerRow

                settingsFieldRow(
                    label: "OpenClaw Agent",
                    detail: "对应 openclaw agent --agent 参数，默认 main。",
                    text: Binding(
                        get: { appState.agentSettings.openclawAgentID },
                        set: { appState.agentSettings.openclawAgentID = $0 }
                    ),
                    placeholder: "main"
                )

                dividerRow

                stepperRow(
                    label: "操控超时 (秒)",
                    detail: "单次 computer_use 交给 OpenClaw 的最长等待时间。",
                    value: Binding(
                        get: { Int(appState.agentSettings.computerUseTimeout) },
                        set: { appState.agentSettings.computerUseTimeout = TimeInterval(max(30, $0)) }
                    ),
                    range: 30...900,
                    step: 30
                )

                dividerRow

                OpenClawStatusRow()
            }

            settingsCard(title: "通知") {
                Toggle("对话完成时系统通知", isOn: Binding(
                    get: { UserDefaults.standard.object(forKey: "ds_turnNotifications") as? Bool ?? true },
                    set: { UserDefaults.standard.set($0, forKey: "ds_turnNotifications") }
                ))
                .toggleStyle(.switch)
                Toggle("自动跟随 Dev URL 到浏览器", isOn: Binding(
                    get: { UserDefaults.standard.object(forKey: "ds_autoFollowDevURL") as? Bool ?? true },
                    set: { UserDefaults.standard.set($0, forKey: "ds_autoFollowDevURL") }
                ))
                .toggleStyle(.switch)
            }

            RuntimeDiagnosticsView()

            settingsCard(title: "运行时与生态") {
                Toggle("Token 经济（压缩工具结果）", isOn: Binding(
                    get: { appState.agentSettings.tokenEconomyEnabled },
                    set: { appState.agentSettings.tokenEconomyEnabled = $0 }
                ))
                .toggleStyle(.switch)
                dividerRow
                Toggle("Web 工具 (web_fetch / web_search)", isOn: Binding(
                    get: { appState.agentSettings.webToolsEnabled },
                    set: { appState.agentSettings.webToolsEnabled = $0 }
                ))
                .toggleStyle(.switch)
            }

            settingsCard(title: "MCP") {
                MCPSettingsPanel()
            }

            settingsCard(title: "Skills") {
                SkillSettingsPanel()
            }

            settingsCard(title: "温度") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Temperature")
                        .font(.system(size: 13, weight: .medium))
                    Slider(
                        value: Binding(
                            get: { appState.agentSettings.temperature },
                            set: { appState.agentSettings.temperature = min(max($0, 0), 2) }
                        ),
                        in: 0...2,
                        step: 0.1
                    )
                    Text(String(format: "%.1f", appState.agentSettings.temperature))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func categorySection(title: String, items: [SettingsCategory]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.bottom, 4)

            ForEach(items, id: \.self) { item in
                SettingsCategoryRow(item: item, isSelected: selection == item) {
                    selection = item
                }
            }
        }
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 8)

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
        .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: Theme.rCard, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.rCard, style: .continuous)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }

    private func settingsValueRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.vertical, 9)
    }

    private func settingsFieldRow(label: String, detail: String, text: Binding<String>, placeholder: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 8)
            }

            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
        .padding(.vertical, 9)
    }

    private func settingsPickerRow<Value: Hashable, Content: View>(
        label: String,
        detail: String,
        selection: Binding<Value>,
        items: [Value],
        @ViewBuilder content: @escaping (Value) -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 13, weight: .medium))

            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Picker(label, selection: selection) {
                ForEach(items, id: \.self) { item in
                    content(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
        .padding(.vertical, 9)
    }

    private func stepperRow(label: String, detail: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int = 1) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
                Text("\(value.wrappedValue)")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }

            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Stepper("", value: value, in: range, step: step)
                .labelsHidden()
        }
        .padding(.vertical, 9)
    }

    private var dividerRow: some View {
        Divider().opacity(0.4)
    }

    private var primaryItems: [SettingsCategory] {
        [.general, .model, .usage, .archive]
    }

    private var appearanceItems: [SettingsCategory] {
        [.appearance]
    }

    private var advancedItems: [SettingsCategory] {
        [.advanced]
    }

    private func colorSchemeLabel(_ value: String) -> String {
        switch value {
        case "light":
            return "浅色"
        case "dark":
            return "深色"
        default:
            return "跟随系统"
        }
    }
}

private struct SettingsCategoryRow: View {
    let item: SettingsCategory
    let isSelected: Bool
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .font(.system(size: 14, weight: .regular))
                    .frame(width: 18)
                    .foregroundStyle(.secondary)
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? .primary : .secondary)
            .frame(height: 26)
            .padding(.horizontal, 8)
            .background(backgroundFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var backgroundFill: Color {
        if isSelected { return Theme.selectionFill }
        if hovering { return Theme.hoverFill }
        return .clear
    }
}

enum SettingsCategory: Hashable {
    case general
    case usage
    case appearance
    case model
    case archive
    case advanced

    var title: String {
        switch self {
        case .general:
            return "常规"
        case .usage:
            return "用量"
        case .appearance:
            return "外观"
        case .model:
            return "模型与 API"
        case .archive:
            return "归档"
        case .advanced:
            return "高级"
        }
    }

    var subtitle: String {
        switch self {
        case .general:
            return "会话、权限和批准策略"
        case .usage:
            return "Token、费用和缓存统计"
        case .appearance:
            return "主题与界面表现"
        case .model:
            return "默认模型和接口配置"
        case .archive:
            return "查看、恢复或删除已归档的对话"
        case .advanced:
            return "生成参数与调优选项"
        }
    }

    var icon: String {
        switch self {
        case .general:
            return "gearshape"
        case .usage:
            return "chart.bar"
        case .appearance:
            return "paintbrush"
        case .model:
            return "cpu"
        case .archive:
            return "archivebox"
        case .advanced:
            return "slider.horizontal.3"
        }
    }
}

// MARK: - OpenClaw status

private struct OpenClawStatusRow: View {
    @State private var status = "检查中…"
    @State private var isChecking = true

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "globe")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 4) {
                Text("OpenClaw 状态")
                    .font(.system(size: 13, weight: .medium))
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Computer Use 需 Gateway 运行；Codex 模式下在 OpenClaw 执行 /codex computer-use install。")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            Spacer()
            Button("刷新") { refresh() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isChecking)
        }
        .padding(.vertical, 4)
        .task { refresh() }
    }

    private func refresh() {
        isChecking = true
        Task {
            let message = await OpenClawService.gatewayStatusMessage()
            await MainActor.run {
                status = message
                isChecking = false
            }
        }
    }
}
