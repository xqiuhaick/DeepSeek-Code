import SwiftUI

// MARK: - Plugins management (full-window, like Settings)
// Lists plugins, lets the user enable/disable them, set per-tool permission levels,
// edit config, and inspect a per-plugin run log. The native tools appear as a
// non-removable built-in plugin so the surface is consistent.

struct PluginsView: View {
    @Environment(AppState.self) private var appState
    @State private var pane: PluginsPane = .plugin(PluginManager.builtinID)
    @State private var showingAdd = false
    @State private var runLogExpanded = false

    private var manager: PluginManager { appState.pluginManager }
    private var selectedPlugin: Plugin? {
        if case .plugin(let id) = pane {
            return manager.plugins.first { $0.id == id }
        }
        return nil
    }

    var body: some View {
        HStack(spacing: 0) {
            listPane.frame(width: 260)
            PanelDivider()
            detailPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.appBackground)
        .onAppear {
            if case .plugin(let id) = pane, manager.plugins.contains(where: { $0.id == id }) {
                return
            }
            pane = .plugin(manager.plugins.first?.id ?? PluginManager.builtinID)
        }
        .sheet(isPresented: $showingAdd) {
            AddPluginView { plugin in
                manager.addPlugin(plugin)
                pane = .plugin(plugin.id)
            }
        }
    }

    // MARK: List pane

    private var listPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sidebarSection(title: "已安装") {
                        ForEach(manager.plugins) { plugin in
                            pluginRow(plugin)
                        }
                    }

                    sidebarSection(title: "发现") {
                        marketplaceRow
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 16)
            }

            Divider()

            Button { showingAdd = true } label: {
                Label("添加插件", systemImage: "plus")
                    .font(.system(size: 12, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.rSmall))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(Theme.sheetBackground)
    }

    private func sidebarSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.leading, 4)
            content()
        }
    }

    private func pluginRow(_ plugin: Plugin) -> some View {
        let selected = pane == .plugin(plugin.id)
        return Button {
            pane = .plugin(plugin.id)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: plugin.iconSystemName)
                    .font(.system(size: 13))
                    .frame(width: 18)
                    .foregroundStyle(plugin.enabled ? .primary : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(plugin.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(pluginSubtitle(plugin))
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 4)
                if !plugin.enabled {
                    Text("关")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(selected ? Theme.selectionFill : .clear,
                        in: RoundedRectangle(cornerRadius: Theme.rSelected))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var marketplaceRow: some View {
        let selected = pane == .marketplace
        return Button {
            pane = .marketplace
        } label: {
            HStack(spacing: 9) {
                Image(systemName: "storefront")
                    .font(.system(size: 13))
                    .frame(width: 18)
                    .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("插件市场")
                        .font(.system(size: 13, weight: .medium))
                    Text("MCP · Skills")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(selected ? Theme.selectionFill : .clear,
                        in: RoundedRectangle(cornerRadius: Theme.rSelected))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pluginSubtitle(_ plugin: Plugin) -> String {
        let count = plugin.tools.count
        if plugin.builtin {
            return "\(count) 个工具"
        }
        if count > 0 {
            return "\(count) 个工具"
        }
        return "无工具"
    }

    // MARK: Detail pane

    @ViewBuilder
    private var detailPane: some View {
        switch pane {
        case .marketplace:
            PluginMarketplaceView()
        case .plugin:
            if let plugin = selectedPlugin {
                pluginDetail(plugin)
            } else {
                emptyDetail("没有插件")
            }
        }
    }

    private func emptyDetail(_ message: String) -> some View {
        Text(message)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pluginDetail(_ plugin: Plugin) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                detailHeader(plugin)
                toolsSection(plugin)
                if !plugin.config.isEmpty { configSection(plugin) }
                runLogSection(plugin)
            }
            .frame(maxWidth: 820, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.vertical, 32)
        }
        .scrollContentBackground(.hidden)
        .onChange(of: plugin.id) { _, _ in runLogExpanded = false }
    }

    private func detailHeader(_ plugin: Plugin) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text(plugin.name)
                            .font(.system(size: 28, weight: .semibold))
                        HeaderTag(text: "v\(plugin.version)")
                        if plugin.builtin { HeaderTag(text: "内置") }
                    }
                    Text(plugin.summary)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Toggle("", isOn: Binding(
                    get: { plugin.enabled },
                    set: { manager.setEnabled($0, pluginID: plugin.id) }))
                .labelsHidden()
                .toggleStyle(.switch)
            }

            if plugin.builtin {
                HStack(spacing: 16) {
                    statChip(label: "工具", value: "\(plugin.tools.count)")
                    statChip(label: "写入", value: "\(plugin.mutatingToolCount)")
                }
            }

            if !plugin.builtin {
                Button(role: .destructive) {
                    manager.removePlugin(plugin.id)
                    pane = .plugin(manager.plugins.first?.id ?? PluginManager.builtinID)
                } label: {
                    Label("移除插件", systemImage: "trash")
                }
                .controlSize(.small)
            }
        }
    }

    private func statChip(label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11, weight: .semibold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Theme.subtleFill, in: Capsule())
    }

    private func toolsSection(_ plugin: Plugin) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                sectionTitle("暴露的工具", subtitle: "为每个工具设置权限级别")
                Spacer(minLength: 8)
                if plugin.tools.count > 1 {
                    Menu {
                        Button("全部自动") { setAllPermissions(.auto, plugin: plugin) }
                        Button("全部请求时") { setAllPermissions(.onRequest, plugin: plugin) }
                        Button("全部禁用") { setAllPermissions(.never, plugin: plugin) }
                    } label: {
                        Text("批量设置")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Theme.subtleFill, in: Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
            }

            if plugin.tools.isEmpty {
                Text("该插件未声明工具。")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 8)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(toolGroups(for: plugin)) { group in
                        toolGroupCard(plugin: plugin, group: group)
                    }
                }
            }
        }
    }

    private func toolGroupCard(plugin: Plugin, group: ToolGroup) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !group.title.isEmpty {
                Text(group.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
            }

            let tools = group.tools(in: plugin)
            ForEach(Array(tools.enumerated()), id: \.element.id) { idx, tool in
                if idx > 0 || !group.title.isEmpty {
                    Divider().opacity(0.4).padding(.leading, 12)
                }
                toolRow(plugin: plugin, tool: tool)
            }
        }
        .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
        .overlay(RoundedRectangle(cornerRadius: Theme.rCard).stroke(Theme.hairline, lineWidth: 1))
    }

    private func toolRow(plugin: Plugin, tool: PluginTool) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if let kind = tool.toolKind {
                Image(systemName: kind.sfSymbol)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tool.name)
                        .font(Theme.mono(12, weight: .medium))
                    if tool.mutating { HeaderTag(text: "写入") }
                }
                Text(tool.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Picker("", selection: Binding(
                get: { tool.permission },
                set: { manager.setPermission($0, toolName: tool.name, pluginID: plugin.id) })) {
                ForEach(ToolPolicy.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.rSmall))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func configSection(_ plugin: Plugin) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("配置", subtitle: "插件参数（仅保存在本机）")
            VStack(spacing: 12) {
                ForEach(plugin.config) { field in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(field.label).font(.system(size: 12, weight: .medium))
                        if field.secret {
                            SecureField(field.placeholder, text: configBinding(plugin, field))
                                .textFieldStyle(.roundedBorder)
                        } else {
                            TextField(field.placeholder, text: configBinding(plugin, field))
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                }
            }
            .padding(14)
            .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
            .overlay(RoundedRectangle(cornerRadius: Theme.rCard).stroke(Theme.hairline, lineWidth: 1))
        }
    }

    private func configBinding(_ plugin: Plugin, _ field: PluginConfigField) -> Binding<String> {
        Binding(get: { field.value },
                set: { manager.updateConfig($0, key: field.key, pluginID: plugin.id) })
    }

    @ViewBuilder
    private func runLogSection(_ plugin: Plugin) -> some View {
        let entries = manager.log(for: plugin.id)
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    sectionTitle("运行日志", subtitle: "最近 \(min(entries.count, 50)) 条")
                    Spacer()
                    Button("清空") { manager.clearLog(for: plugin.id) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                DisclosureGroup(isExpanded: $runLogExpanded) {
                    VStack(spacing: 0) {
                        ForEach(Array(entries.prefix(50).enumerated()), id: \.element.id) { idx, entry in
                            if idx > 0 { Divider().opacity(0.4) }
                            HStack(spacing: 10) {
                                Image(systemName: entry.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(entry.success ? Theme.success : Theme.failure)
                                Text(entry.toolName).font(Theme.mono(11, weight: .medium))
                                Text(entry.summary).font(.system(size: 11)).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.tail)
                                Spacer(minLength: 6)
                                if let ms = entry.durationMs {
                                    Text("\(ms)ms").font(.system(size: 10)).foregroundStyle(.tertiary)
                                }
                                Text(entry.timestamp, style: .time).font(.system(size: 10)).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 8)
                        }
                    }
                    .padding(.horizontal, 12)
                    .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
                    .overlay(RoundedRectangle(cornerRadius: Theme.rCard).stroke(Theme.hairline, lineWidth: 1))
                    .padding(.top, 6)
                } label: {
                    Text("查看记录")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func setAllPermissions(_ policy: ToolPolicy, plugin: Plugin) {
        for tool in plugin.tools {
            manager.setPermission(policy, toolName: tool.name, pluginID: plugin.id)
        }
    }

    private func toolGroups(for plugin: Plugin) -> [ToolGroup] {
        guard plugin.builtin else {
            return [ToolGroup(id: "all", title: "", names: plugin.tools.map(\.name))]
        }
        let groups: [(String, String, [String])] = [
            ("files", "文件", ["read_file", "write_file", "edit_file", "list_dir"]),
            ("search", "搜索", ["grep"]),
            ("shell", "命令", ["run_command"]),
            ("plan", "规划", ["update_plan"]),
            ("web", "网络", ["web_fetch", "web_search"]),
            ("system", "系统", ["computer_use"]),
        ]
        return groups.compactMap { id, title, names in
            let present = names.filter { name in plugin.tools.contains { $0.name == name } }
            guard !present.isEmpty else { return nil }
            return ToolGroup(id: id, title: title, names: present)
        }
    }
}

// MARK: - Navigation

private enum PluginsPane: Equatable {
    case plugin(UUID)
    case marketplace
}

private struct ToolGroup: Identifiable {
    let id: String
    let title: String
    let names: [String]

    func tools(in plugin: Plugin) -> [PluginTool] {
        let byName = Dictionary(uniqueKeysWithValues: plugin.tools.map { ($0.name, $0) })
        return names.compactMap { byName[$0] }
    }
}

// MARK: - Add plugin sheet

private struct AddPluginView: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: (Plugin) -> Void

    @State private var name = ""
    @State private var summary = ""
    @State private var configKey = ""
    @State private var configLabel = ""

    var body: some View {
        VStack(spacing: 0) {
            Text("添加插件").font(.headline).padding(.top, 16)
            Form {
                Section("基本信息") {
                    TextField("名称", text: $name)
                    TextField("简介", text: $summary)
                }
                Section("可选配置项") {
                    TextField("配置键，如 api_key", text: $configKey)
                    TextField("显示名称，如 API Key", text: $configLabel)
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Button("取消") { dismiss() }
                Spacer()
                Button("添加") { save() }
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        name.trimmingCharacters(in: .whitespaces).isEmpty
                            ? Theme.subtleFill.opacity(0.5)
                            : Theme.subtleFill,
                        in: Capsule()
                    )
                    .buttonStyle(.plain)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(12)
        }
        .frame(width: 420, height: 380)
    }

    private func save() {
        var config: [PluginConfigField] = []
        let key = configKey.trimmingCharacters(in: .whitespaces)
        if !key.isEmpty {
            config.append(PluginConfigField(key: key,
                                            label: configLabel.isEmpty ? key : configLabel,
                                            value: "",
                                            placeholder: ""))
        }
        let plugin = Plugin(
            name: name.trimmingCharacters(in: .whitespaces),
            summary: summary.isEmpty ? "自定义插件" : summary,
            enabled: true,
            builtin: false,
            tools: [],
            config: config)
        onSave(plugin)
        dismiss()
    }
}
