import SwiftUI

// MARK: - Plugins management (full-window, like Settings)
// Lists plugins, lets the user enable/disable them, set per-tool permission levels,
// edit config, and inspect a per-plugin run log. The native tools appear as a
// non-removable built-in plugin so the surface is consistent.

struct PluginsView: View {
    @Environment(AppState.self) private var appState
    @State private var selection: UUID?
    @State private var showingAdd = false

    private var manager: PluginManager { appState.pluginManager }
    private var selectedPlugin: Plugin? {
        manager.plugins.first { $0.id == selection } ?? manager.plugins.first
    }

    var body: some View {
        HStack(spacing: 0) {
            listPane.frame(width: 240)
            Divider().opacity(0.35)
            detailPane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.appBackground)
        .onAppear { if selection == nil { selection = manager.plugins.first?.id } }
        .sheet(isPresented: $showingAdd) {
            AddPluginView { plugin in
                manager.addPlugin(plugin)
                selection = plugin.id
            }
        }
    }

    // MARK: List pane

    private var listPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                appState.showPluginsPanel = false
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .medium))
                    Text("返回应用").font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(manager.plugins) { plugin in
                        pluginRow(plugin)
                    }
                }
                .padding(10)
            }

            Divider()
            Button {
                showingAdd = true
            } label: {
                Label("添加插件", systemImage: "plus").font(.system(size: 12, weight: .medium))
                    .padding(.horizontal, 12).padding(.vertical, 10)
            }
            .buttonStyle(.plain)
        }
        .background(Theme.panelBackground)
    }

    private func pluginRow(_ plugin: Plugin) -> some View {
        Button {
            selection = plugin.id
        } label: {
            HStack(spacing: 9) {
                Image(systemName: plugin.iconSystemName)
                    .font(.system(size: 13)).frame(width: 18)
                    .foregroundStyle(plugin.enabled ? Theme.accent : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(plugin.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Text("\(plugin.tools.count) 个工具")
                        .font(.system(size: 10)).foregroundStyle(.tertiary)
                }
                Spacer(minLength: 4)
                if !plugin.enabled {
                    Text("已禁用").font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(selection == plugin.id ? Theme.selectionFill : .clear,
                        in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Detail pane

    @ViewBuilder
    private var detailPane: some View {
        if let plugin = selectedPlugin {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    detailHeader(plugin)
                    toolsSection(plugin)
                    if !plugin.config.isEmpty { configSection(plugin) }
                    runLogSection(plugin)
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(.horizontal, 40).padding(.vertical, 32)
            }
            .scrollContentBackground(.hidden)
        } else {
            Text("没有插件").foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func detailHeader(_ plugin: Plugin) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(systemName: plugin.iconSystemName)
                    .font(.system(size: 24)).foregroundStyle(Theme.accent)
                    .frame(width: 40)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(plugin.name).font(.system(size: 20, weight: .semibold))
                        HeaderTag(text: "v\(plugin.version)")
                        if plugin.builtin { HeaderTag(text: "内置") }
                    }
                    Text(plugin.summary).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { plugin.enabled },
                    set: { manager.setEnabled($0, pluginID: plugin.id) }))
                .labelsHidden().toggleStyle(.switch).tint(Theme.accent)
            }
            if !plugin.builtin {
                Button(role: .destructive) {
                    manager.removePlugin(plugin.id)
                    selection = manager.plugins.first?.id
                } label: { Label("移除插件", systemImage: "trash") }
                .controlSize(.small)
            }
        }
    }

    private func toolsSection(_ plugin: Plugin) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("暴露的工具", subtitle: "为每个工具设置权限级别")
            if plugin.tools.isEmpty {
                Text("该插件未声明工具。").font(.system(size: 12)).foregroundStyle(.tertiary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(plugin.tools.enumerated()), id: \.element.id) { idx, tool in
                        if idx > 0 { Divider().opacity(0.4) }
                        toolRow(plugin: plugin, tool: tool)
                    }
                }
                .padding(.horizontal, 12)
                .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
                .overlay(RoundedRectangle(cornerRadius: Theme.rCard).stroke(Theme.hairline, lineWidth: 1))
            }
        }
    }

    private func toolRow(plugin: Plugin, tool: PluginTool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(tool.name).font(Theme.mono(12, weight: .medium))
                    if tool.mutating { HeaderTag(text: "写入") }
                }
                Text(tool.detail).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Picker("", selection: Binding(
                get: { tool.permission },
                set: { manager.setPermission($0, toolName: tool.name, pluginID: plugin.id) })) {
                ForEach(ToolPolicy.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .labelsHidden().pickerStyle(.menu).fixedSize()
        }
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

    private func runLogSection(_ plugin: Plugin) -> some View {
        let entries = manager.log(for: plugin.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("运行日志", subtitle: "最近的工具调用记录")
                Spacer()
                if !entries.isEmpty {
                    Button("清空") { manager.clearLog(for: plugin.id) }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Theme.accent)
                }
            }
            if entries.isEmpty {
                Text("暂无调用记录。").font(.system(size: 12)).foregroundStyle(.tertiary).padding(.vertical, 8)
            } else {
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
                            if let ms = entry.durationMs { Text("\(ms)ms").font(.system(size: 10)).foregroundStyle(.tertiary) }
                            Text(entry.timestamp, style: .time).font(.system(size: 10)).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 12)
                .background(Theme.panelBackground, in: RoundedRectangle(cornerRadius: Theme.rCard))
                .overlay(RoundedRectangle(cornerRadius: Theme.rCard).stroke(Theme.hairline, lineWidth: 1))
            }
        }
    }

    private func sectionTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
        }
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
                    .buttonStyle(.borderedProminent)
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
