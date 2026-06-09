import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var appState
    @AppStorage("ds_colorScheme") private var colorScheme = "system"
    @State private var selection: SettingsCategory = .general

    var body: some View {
        HStack(spacing: 0) {
            categoryPane
                .frame(width: 224)
            Divider().opacity(0.35)
            detailPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.appBackground)
    }

    private var categoryPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    appState.showSettingsPanel = false
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .medium))
                        Text("返回应用")
                            .font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 4)

                categorySection(title: "常用", items: primaryItems)
                categorySection(title: "界面", items: appearanceItems)
                categorySection(title: "高级", items: advancedItems)
            }
            .padding(14)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.panelBackground)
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
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 8)
                .padding(.bottom, 2)

            ForEach(items, id: \.self) { item in
                Button {
                    selection = item
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.icon)
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 14)
                        Text(item.title)
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(selection == item ? .primary : .secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        selection == item ? Color.primary.opacity(0.07) : .clear,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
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
        [.general, .model, .usage]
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

enum SettingsCategory: Hashable {
    case general
    case usage
    case appearance
    case model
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
        case .advanced:
            return "slider.horizontal.3"
        }
    }
}
