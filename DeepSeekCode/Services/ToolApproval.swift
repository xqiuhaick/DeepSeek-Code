import Foundation

// MARK: - Tool approval analysis
// Produces the Codex-style "what is about to happen" summary shown in the approval
// card: working directory, whether files are touched, a risk rating with reasons,
// new-vs-overwrite, workspace escape, and (for writes) a pre-execution diff preview.

enum RiskLevel: String, Codable, Hashable {
    case low, medium, high

    var label: String {
        switch self {
        case .low:    return "低风险"
        case .medium: return "中风险"
        case .high:   return "高风险"
        }
    }
}

struct ToolApprovalInfo: Sendable {
    var workingDirectory: String?
    var modifiesFiles: Bool
    var risk: RiskLevel
    var riskReasons: [String]
    var targetPath: String?        // workspace-relative target for path tools
    var isOverwrite: Bool
    var escapesWorkspace: Bool
    var previewDiff: String?
    var commandText: String?

    // MARK: Round-trip with RuntimeEvent / TurnBlock metadata dictionaries.

    func metadataDict() -> [String: String] {
        var d: [String: String] = [
            "ap_risk": risk.rawValue,
            "ap_modifies": modifiesFiles ? "1" : "0",
            "ap_overwrite": isOverwrite ? "1" : "0",
            "ap_escapes": escapesWorkspace ? "1" : "0"
        ]
        if let workingDirectory { d["ap_cwd"] = workingDirectory }
        if let targetPath { d["ap_target"] = targetPath }
        if let commandText { d["ap_command"] = commandText }
        if !riskReasons.isEmpty { d["ap_reasons"] = riskReasons.joined(separator: "‖") }
        return d
    }

    static func fromMetadata(_ dict: [String: String]?) -> ToolApprovalInfo? {
        guard let dict, let riskRaw = dict["ap_risk"], let risk = RiskLevel(rawValue: riskRaw) else { return nil }
        return ToolApprovalInfo(
            workingDirectory: dict["ap_cwd"],
            modifiesFiles: dict["ap_modifies"] == "1",
            risk: risk,
            riskReasons: dict["ap_reasons"].map { $0.components(separatedBy: "‖") } ?? [],
            targetPath: dict["ap_target"],
            isOverwrite: dict["ap_overwrite"] == "1",
            escapesWorkspace: dict["ap_escapes"] == "1",
            previewDiff: nil,
            commandText: dict["ap_command"]
        )
    }
}

enum ToolApproval {

    /// Shell tokens that warrant a high-risk rating.
    private static let dangerousPatterns: [(pattern: String, reason: String)] = [
        ("rm -rf",        "递归强制删除 (rm -rf)"),
        ("rm -fr",        "递归强制删除 (rm -fr)"),
        ("sudo",          "提权执行 (sudo)"),
        ("mkfs",          "格式化文件系统"),
        ("dd ",           "原始磁盘写入 (dd)"),
        (":(){",          "fork 炸弹"),
        ("> /dev/",       "写入设备文件"),
        ("git push",      "推送到远端仓库"),
        ("--force",       "强制操作 (--force)"),
        ("-f origin",     "强制推送"),
        ("curl",          "网络下载并可能执行"),
        ("wget",          "网络下载并可能执行"),
        ("chmod 777",     "放开全部权限 (chmod 777)"),
        ("npm publish",   "发布软件包"),
        ("pod trunk",     "发布软件包")
    ]

    /// Shell tokens that suggest the command mutates the filesystem.
    private static let mutatingTokens = [
        "rm ", "mv ", "cp ", "mkdir", "touch", "rmdir", "ln ",
        ">", ">>", "sed -i", "tee ", "chmod", "chown",
        "git add", "git commit", "git checkout", "git reset", "git rm", "git mv",
        "npm install", "npm i ", "yarn add", "pip install", "pip3 install",
        "brew install", "swift package", "xcodebuild"
    ]

    static func analyze(_ call: ToolCall, workspace: String?, permission: PermissionMode) -> ToolApprovalInfo {
        switch call.kind {
        case .runCommand:
            return analyzeCommand(call, workspace: workspace)
        case .writeFile, .editFile:
            return analyzeWrite(call, workspace: workspace, permission: permission)
        case .readFile, .listDir, .grep:
            return ToolApprovalInfo(
                workingDirectory: workspace, modifiesFiles: false, risk: .low,
                riskReasons: [], targetPath: call.string("path"), isOverwrite: false,
                escapesWorkspace: pathEscapes(call.string("path"), workspace: workspace, permission: permission),
                previewDiff: nil, commandText: nil)
        case .webFetch, .webSearch:
            return ToolApprovalInfo(
                workingDirectory: workspace, modifiesFiles: false, risk: .low,
                riskReasons: [], targetPath: call.string("url") ?? call.string("query"),
                isOverwrite: false, escapesWorkspace: false, previewDiff: nil, commandText: nil)
        case .computerUse:
            let task = call.string("task") ?? ""
            return ToolApprovalInfo(
                workingDirectory: workspace,
                modifiesFiles: true,
                risk: .high,
                riskReasons: [
                    "通过 OpenClaw 控制本机（打开应用、浏览器、桌面操作）",
                    "需要 OpenClaw Gateway 运行，并可能触发系统权限提示"
                ],
                targetPath: nil,
                isOverwrite: false,
                escapesWorkspace: true,
                previewDiff: nil,
                commandText: task)
        case .updatePlan, nil:
            return ToolApprovalInfo(
                workingDirectory: workspace, modifiesFiles: false, risk: .low,
                riskReasons: [], targetPath: nil, isOverwrite: false,
                escapesWorkspace: false, previewDiff: nil, commandText: nil)
        }
    }

    private static func analyzeCommand(_ call: ToolCall, workspace: String?) -> ToolApprovalInfo {
        let command = call.string("command") ?? ""
        let lower = command.lowercased()
        var reasons: [String] = []
        var risk: RiskLevel = .low

        for entry in dangerousPatterns where lower.contains(entry.pattern) {
            reasons.append(entry.reason)
            risk = .high
        }

        let modifies = mutatingTokens.contains { lower.contains($0) }
        if modifies, risk == .low {
            risk = .medium
            reasons.append("可能修改文件系统")
        }
        if workspace == nil {
            reasons.append("未设置工作区，命令在主目录执行")
            if risk == .low { risk = .medium }
        }

        return ToolApprovalInfo(
            workingDirectory: workspace ?? "~",
            modifiesFiles: modifies,
            risk: risk,
            riskReasons: reasons,
            targetPath: nil,
            isOverwrite: false,
            escapesWorkspace: false,
            previewDiff: nil,
            commandText: command)
    }

    private static func analyzeWrite(_ call: ToolCall, workspace: String?, permission: PermissionMode) -> ToolApprovalInfo {
        let rel = call.string("path")
        let escapes = pathEscapes(rel, workspace: workspace, permission: permission)
        var reasons: [String] = []
        var risk: RiskLevel = .medium
        if escapes {
            risk = .high
            reasons.append("路径超出工作区")
        }

        // Resolve absolute path for existence + preview, mirroring ToolExecutor.resolve.
        let abs = resolveAbsolute(rel, workspace: workspace)
        let existed = abs.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil } != nil
        let old = (existed ? abs.flatMap { try? String(contentsOfFile: $0, encoding: .utf8) } : nil) ?? ""

        var preview: String?
        if call.kind == .writeFile {
            let newContent = call.string("content") ?? ""
            preview = ToolExecutor.unifiedDiff(old: old, new: newContent)
            if existed { reasons.append("覆盖已存在的文件") } else { reasons.append("创建新文件") }
        } else { // editFile
            let target = call.string("old_string") ?? ""
            let replacement = call.string("new_string") ?? ""
            if !target.isEmpty, old.components(separatedBy: target).count - 1 == 1 {
                let updated = old.replacingOccurrences(of: target, with: replacement)
                preview = ToolExecutor.unifiedDiff(old: old, new: updated)
            } else {
                preview = "- \(target.prefix(400))\n+ \(replacement.prefix(400))"
            }
            reasons.append("替换文件中的片段")
        }

        return ToolApprovalInfo(
            workingDirectory: workspace,
            modifiesFiles: true,
            risk: risk,
            riskReasons: reasons,
            targetPath: rel,
            isOverwrite: existed,
            escapesWorkspace: escapes,
            previewDiff: preview,
            commandText: nil)
    }

    // MARK: Path helpers (mirror ToolExecutor.resolve containment semantics)

    private static func resolveAbsolute(_ raw: String?, workspace: String?) -> String? {
        let rawPath = (raw ?? "").trimmingCharacters(in: .whitespaces)
        guard !rawPath.isEmpty else { return nil }
        let expanded = (rawPath as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return (expanded as NSString).standardizingPath }
        guard let workspace, !workspace.isEmpty else { return nil }
        let base = URL(fileURLWithPath: workspace).standardizedFileURL
        return base.appendingPathComponent(rawPath).standardizedFileURL.path
    }

    private static func pathEscapes(_ raw: String?, workspace: String?, permission: PermissionMode) -> Bool {
        guard permission != .fullAccess else { return false }
        let rawPath = (raw ?? "").trimmingCharacters(in: .whitespaces)
        guard !rawPath.isEmpty else { return false }
        let expanded = (rawPath as NSString).expandingTildeInPath
        guard let workspace, !workspace.isEmpty else { return false }
        let base = URL(fileURLWithPath: workspace).standardizedFileURL
        let joined = base.appendingPathComponent(rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath)
            .standardizedFileURL
        let basePrefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        return joined.path != base.path && !joined.path.hasPrefix(basePrefix)
    }
}
