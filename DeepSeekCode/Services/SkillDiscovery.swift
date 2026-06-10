import Foundation

// MARK: - Skill discovery

struct DiscoveredSkill: Identifiable, Codable, Hashable {
    var id: String { name }
    var name: String
    var summary: String
    var path: String
    var scope: SkillScope = .global
    var slashCommand: String { "/skill:\(name)" }
}

struct SkillLoadResult {
    var skills: [LoadedSkill]
    var errors: [SkillValidationError]
}

enum SkillDiscovery {

    static func configuredRoots(workspacePath: String? = nil, extraRoots: [String] = []) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        var roots: [URL] = []
        if let ws = workspacePath, !ws.isEmpty {
            let base = URL(fileURLWithPath: ws)
            for sub in [".agents/skills", ".codex/skills", "skills"] {
                roots.append(base.appendingPathComponent(sub))
            }
        }
        roots.append(home.appendingPathComponent(".agents/skills"))
        roots.append(home.appendingPathComponent(".cursor/skills-cursor"))
        roots.append(home.appendingPathComponent(".cursor/skills"))
        roots.append(home.appendingPathComponent(".codex/skills"))
        roots.append(home.appendingPathComponent(".kun/skills"))
        roots.append(home.appendingPathComponent(".deepseekgui/skills"))
        roots.append(home.appendingPathComponent(".deepseekcode/skills"))
        for extra in extraRoots where !extra.isEmpty {
            let expanded = (extra as NSString).expandingTildeInPath
            roots.append(URL(fileURLWithPath: expanded))
        }
        return uniqueRoots(roots)
    }

    static func discover(roots: [URL]? = nil, workspacePath: String? = nil, extraRoots: [String] = []) -> [DiscoveredSkill] {
        loadAll(roots: roots ?? configuredRoots(workspacePath: workspacePath, extraRoots: extraRoots)).skills.map {
            DiscoveredSkill(
                name: $0.name,
                summary: $0.description ?? "Skill at \($0.root)",
                path: $0.root,
                scope: $0.scope
            )
        }
    }

    static func loadAll(roots: [URL]? = nil, workspacePath: String? = nil, extraRoots: [String] = []) -> SkillLoadResult {
        let scanRoots = roots ?? configuredRoots(workspacePath: workspacePath, extraRoots: extraRoots)
        var skills: [LoadedSkill] = []
        var errors: [SkillValidationError] = []
        var seen = Set<String>()
        for root in scanRoots {
            let scope: SkillScope = root.path.contains("/.agents/") || root.path.hasSuffix("/skills") ? .project : .global
            let candidates = packageCandidates(at: root)
            if candidates.isEmpty, !FileManager.default.fileExists(atPath: root.path) { continue }
            for candidate in candidates {
                do {
                    if let loaded = try loadSkill(at: candidate, scope: scope), seen.insert(loaded.id).inserted {
                        skills.append(loaded)
                    }
                } catch {
                    errors.append(SkillValidationError(root: candidate, message: error.localizedDescription))
                }
            }
        }
        return SkillLoadResult(skills: skills.sorted { $0.name < $1.name }, errors: errors)
    }

    static func loadSkillPrompt(name: String, workspacePath: String? = nil, extraRoots: [String] = []) -> String? {
        let all = loadAll(workspacePath: workspacePath, extraRoots: extraRoots)
        guard let skill = all.skills.first(where: { $0.name == name || $0.id == name }) else { return nil }
        return try? String(contentsOf: URL(fileURLWithPath: skill.entryPath), encoding: .utf8)
    }

    // MARK: - Install

    static func installTemplate(id: String) throws -> String {
        guard let template = SkillMarketplaceTemplates.template(for: id) else {
            return "未知 Skill 模板"
        }
        let dest = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".agents/skills/\(template.name)")
        if FileManager.default.fileExists(atPath: dest.path) {
            return "已存在：\(template.name)"
        }
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        try template.manifest.write(to: dest.appendingPathComponent("skill.json"), atomically: true, encoding: .utf8)
        try template.skillMD.write(to: dest.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        return "已安装 Skill：\(template.name)"
    }

    // MARK: - Private

    private static func uniqueRoots(_ roots: [URL]) -> [URL] {
        var seen = Set<String>()
        return roots.filter { seen.insert($0.path).inserted }
    }

    private static func packageCandidates(at root: URL) -> [String] {
        if hasSkillPackage(at: root.path) { return [root.path] }
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        return entries.compactMap { entry -> String? in
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDir), isDir.boolValue else { return nil }
            return hasSkillPackage(at: entry.path) ? entry.path : nil
        }
    }

    private static func hasSkillPackage(at path: String) -> Bool {
        let base = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: base.appendingPathComponent("skill.json").path)
            || FileManager.default.fileExists(atPath: base.appendingPathComponent("SKILL.md").path)
    }

    private static func loadSkill(at path: String, scope: SkillScope) throws -> LoadedSkill? {
        let dir = URL(fileURLWithPath: path)
        let manifestURL = dir.appendingPathComponent("skill.json")
        if FileManager.default.fileExists(atPath: manifestURL.path) {
            let data = try Data(contentsOf: manifestURL)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
            let name = json["name"] as? String ?? dir.lastPathComponent
            let id = json["id"] as? String ?? name
            let entry = json["entry"] as? String ?? "SKILL.md"
            let triggers = parseTriggers(json["triggers"])
            let allowedTools = json["allowedTools"] as? [String] ?? []
            let priority = json["priority"] as? Int ?? 0
            let version = json["version"] as? String ?? "0.0.0"
            let description = json["description"] as? String ?? json["summary"] as? String
            let entryPath = dir.appendingPathComponent(entry).path
            guard FileManager.default.fileExists(atPath: entryPath) else {
                throw NSError(domain: "SkillDiscovery", code: 1, userInfo: [NSLocalizedDescriptionKey: "Entry not found: \(entry)"])
            }
            return LoadedSkill(
                id: id, name: name, description: description, version: version,
                root: path, entryPath: entryPath, triggers: triggers,
                allowedTools: allowedTools, priority: priority, legacy: false, scope: scope
            )
        }
        let md = dir.appendingPathComponent("SKILL.md")
        guard FileManager.default.fileExists(atPath: md.path) else { return nil }
        let text = (try? String(contentsOf: md, encoding: .utf8)) ?? ""
        let frontmatter = parseFrontmatter(text)
        let name = frontmatter.name ?? dir.lastPathComponent
        let summary = frontmatter.description ?? readLegacySummary(text)
        return LoadedSkill(
            id: name, name: name, description: summary,
            version: "0.0.0", root: path, entryPath: md.path,
            triggers: SkillTriggers(commands: ["/skill:\(name)"]),
            allowedTools: [], priority: 0, legacy: true, scope: scope
        )
    }

    private static func parseTriggers(_ value: Any?) -> SkillTriggers {
        guard let dict = value as? [String: Any] else { return SkillTriggers() }
        return SkillTriggers(
            commands: dict["commands"] as? [String] ?? [],
            promptPatterns: dict["promptPatterns"] as? [String] ?? [],
            fileTypes: dict["fileTypes"] as? [String] ?? []
        )
    }

    private static func readLegacySummary(_ text: String) -> String? {
        let body = stripFrontmatter(text)
        return body.components(separatedBy: .newlines)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("#") }
            .map { String($0.prefix(200)) }
    }

    private static func parseFrontmatter(_ text: String) -> (name: String?, description: String?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("---") else { return (nil, nil) }
        let lines = trimmed.components(separatedBy: .newlines)
        guard lines.count > 2 else { return (nil, nil) }
        guard let end = lines[1...].firstIndex(where: { $0 == "---" }) else { return (nil, nil) }

        var name: String?
        var description: String?
        var collectingDescription = false
        var descriptionLines: [String] = []

        for line in lines[1..<end] {
            if collectingDescription {
                let next = line.trimmingCharacters(in: .whitespaces)
                if !next.isEmpty { descriptionLines.append(next) }
                continue
            }
            if line.hasPrefix("name:") {
                name = APIFunctionNaming.stripYAMLQuotes(String(line.dropFirst(5).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("description:") {
                let inline = APIFunctionNaming.stripYAMLQuotes(String(line.dropFirst(12).trimmingCharacters(in: .whitespaces)))
                if inline.isEmpty || ["|", "|-", ">", ">-"].contains(inline) {
                    collectingDescription = true
                } else {
                    description = inline
                }
            }
        }
        if description == nil, !descriptionLines.isEmpty {
            description = descriptionLines.joined(separator: " ")
        }
        return (name, description.map { String($0.prefix(300)) })
    }

    private static func stripFrontmatter(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("---") else { return text }
        let lines = trimmed.components(separatedBy: .newlines)
        guard lines.count > 2 else { return text }
        for i in 1..<lines.count where lines[i] == "---" {
            return lines[(i + 1)...].joined(separator: "\n")
        }
        return text
    }
}

struct MarketplaceEntry: Identifiable, Hashable {
    let id: String
    let name: String
    let summary: String
    let category: String

    static let recommended: [MarketplaceEntry] = [
        MarketplaceEntry(id: "filesystem", name: "Filesystem MCP", summary: "增强文件系统 MCP 服务器", category: "MCP"),
        MarketplaceEntry(id: "git", name: "Git MCP", summary: "Git 操作 MCP 服务器", category: "MCP"),
        MarketplaceEntry(id: "browser", name: "Browser MCP", summary: "浏览器自动化 MCP", category: "MCP"),
        MarketplaceEntry(id: "commit", name: "Commit Skill", summary: "规范化 git commit 消息", category: "Skill"),
        MarketplaceEntry(id: "review", name: "Code Review Skill", summary: "结构化代码审查", category: "Skill"),
    ]
}

enum SkillMarketplaceTemplates {
    struct Template { let name: String; let manifest: String; let skillMD: String }

    static func template(for id: String) -> Template? {
        switch id {
        case "commit":
            return Template(
                name: "commit",
                manifest: """
                {"id":"commit","name":"commit","description":"规范化 git commit 消息","version":"1.0.0","entry":"SKILL.md","triggers":{"commands":["/commit"],"promptPatterns":["commit message","写 commit"]},"allowedTools":["run_command","read_file"],"priority":10}
                """,
                skillMD: """
                # Commit Skill
                帮助用户撰写规范的 Conventional Commits 消息。
                1. 先 `git diff` / `git status` 了解变更
                2. 用 type(scope): subject 格式
                3. body 说明 why，不超过 72 字符标题
                """
            )
        case "review":
            return Template(
                name: "code-review",
                manifest: """
                {"id":"code-review","name":"code-review","description":"结构化代码审查","version":"1.0.0","entry":"SKILL.md","triggers":{"commands":["/review"],"promptPatterns":["code review","审查代码"],"fileTypes":["swift","ts","py"]},"allowedTools":["read_file","grep","list_dir"],"priority":10}
                """,
                skillMD: """
                # Code Review Skill
                按严重程度输出 findings：critical / major / minor / nit。
                每条包含：文件、问题、建议修复。优先安全与正确性。
                """
            )
        default:
            return nil
        }
    }
}
