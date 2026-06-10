import Foundation

// MARK: - Skill runtime (manifest, auto-activation, context injection)

struct SkillTriggers: Codable, Hashable {
    var commands: [String] = []
    var promptPatterns: [String] = []
    var fileTypes: [String] = []
}

struct LoadedSkill: Identifiable, Hashable {
    var id: String
    var name: String
    var description: String?
    var version: String
    var root: String
    var entryPath: String
    var triggers: SkillTriggers
    var allowedTools: [String]
    var priority: Int
    var legacy: Bool
    var scope: SkillScope
}

enum SkillScope: String, Codable, Hashable {
    case global
    case project
}

struct SkillActivation: Hashable {
    var skillId: String
    var reason: String
    var score: Int
}

struct SkillTurnResolution: Hashable {
    var activeSkillIds: [String]
    var activations: [SkillActivation]
    var instructions: [String]
    var allowedToolNames: [String]?
    var injectedBytes: Int
}

struct SkillValidationError: Hashable {
    var root: String
    var message: String
}

struct SkillRuntimeDiagnostics: Hashable {
    var enabled: Bool
    var roots: [String]
    var skillCount: Int
    var validationErrors: [SkillValidationError]
    var lastActivations: [SkillActivation]
    var lastInjectedBytes: Int
}

@MainActor
final class SkillRuntime {
    static let shared = SkillRuntime()

    private let activeLimit = 3
    private let instructionBudgetBytes = 24_000
    private var skills: [LoadedSkill] = []
    private var validationErrors: [SkillValidationError] = []
    private var lastActivations: [SkillActivation] = []
    private var lastInjectedBytes = 0

    private init() {}

    func refresh(roots: [URL]? = nil) {
        let discovered = SkillDiscovery.loadAll(roots: roots)
        skills = discovered.skills
        validationErrors = discovered.errors
    }

    func resolveTurn(prompt: String, workspace: String?, filePaths: [String] = [], enabled: Bool = true) -> SkillTurnResolution {
        guard enabled, !skills.isEmpty else {
            return SkillTurnResolution(activeSkillIds: [], activations: [], instructions: [], allowedToolNames: nil, injectedBytes: 0)
        }
        let matches = matchSkills(prompt: prompt, filePaths: filePaths)
        let active = Array(matches.prefix(activeLimit))
        let instructions = buildInstructions(active.map(\.skill))
        let budgeted = capInstructions(instructions, budget: instructionBudgetBytes)
        let allowed = mergedAllowedTools(active.map(\.skill))
        lastActivations = active.map { SkillActivation(skillId: $0.skill.id, reason: $0.reason, score: $0.score) }
        lastInjectedBytes = budgeted.joined().utf8.count
        return SkillTurnResolution(
            activeSkillIds: active.map { $0.skill.id },
            activations: lastActivations,
            instructions: budgeted,
            allowedToolNames: allowed.isEmpty ? nil : allowed,
            injectedBytes: lastInjectedBytes
        )
    }

    func diagnostics(enabled: Bool, roots: [String]) -> SkillRuntimeDiagnostics {
        SkillRuntimeDiagnostics(
            enabled: enabled,
            roots: roots,
            skillCount: skills.count,
            validationErrors: validationErrors,
            lastActivations: lastActivations,
            lastInjectedBytes: lastInjectedBytes
        )
    }

    func allSkills() -> [LoadedSkill] { skills }

    // MARK: - Matching

    private struct Match { var skill: LoadedSkill; var reason: String; var score: Int }

    private func matchSkills(prompt: String, filePaths: [String]) -> [Match] {
        let lower = prompt.lowercased()
        let fileTypes = fileTypesFrom(filePaths: filePaths, prompt: prompt)
        var matches: [Match] = []
        for skill in skills {
            if let explicit = explicitMention(skill: skill, prompt: prompt) {
                matches.append(Match(skill: skill, reason: explicit, score: 1000 + skill.priority))
                continue
            }
            if let cmd = skill.triggers.commands.first(where: { lower.hasPrefix($0.lowercased()) }) {
                matches.append(Match(skill: skill, reason: "command:\(cmd)", score: 900 + skill.priority))
                continue
            }
            if let pattern = skill.triggers.promptPatterns.first(where: { safePatternMatches($0, prompt) }) {
                matches.append(Match(skill: skill, reason: "pattern:\(pattern)", score: 500 + skill.priority))
                continue
            }
            if let ft = skill.triggers.fileTypes.first(where: { fileTypes.contains(normalizeFileType($0)) }) {
                matches.append(Match(skill: skill, reason: "fileType:\(ft)", score: 300 + skill.priority))
            }
        }
        return matches.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.skill.id < $1.skill.id
        }
    }

    private func explicitMention(skill: LoadedSkill, prompt: String) -> String? {
        let markers = ["/skill:\(skill.name)", "/skill:\(skill.id)", skill.name]
        for m in markers where prompt.localizedCaseInsensitiveContains(m) {
            return "explicit:\(m)"
        }
        return nil
    }

    private func buildInstructions(_ skills: [LoadedSkill]) -> [String] {
        skills.compactMap { skill in
            guard let text = try? String(contentsOf: URL(fileURLWithPath: skill.entryPath), encoding: .utf8),
                  !text.isEmpty else { return nil }
            return "[Skill: \(skill.name)]\n\(text)"
        }
    }

    private func capInstructions(_ instructions: [String], budget: Int) -> [String] {
        var used = 0
        var result: [String] = []
        for block in instructions {
            let size = block.utf8.count
            if used + size > budget {
                let remaining = budget - used
                if remaining > 200 {
                    let truncated = String(block.prefix(remaining)) + "\n…(truncated)"
                    result.append(truncated)
                }
                break
            }
            result.append(block)
            used += size
        }
        return result
    }

    private func mergedAllowedTools(_ skills: [LoadedSkill]) -> [String] {
        var set = Set<String>()
        for skill in skills { skill.allowedTools.forEach { set.insert($0) } }
        return set.sorted()
    }

    private func fileTypesFrom(filePaths: [String], prompt: String) -> Set<String> {
        var types = Set<String>()
        for path in filePaths {
            let ext = (path as NSString).pathExtension.lowercased()
            if !ext.isEmpty { types.insert(ext) }
        }
        let pattern = #"\.([a-zA-Z0-9]+)\b"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(prompt.startIndex..., in: prompt)
            regex.enumerateMatches(in: prompt, range: range) { match, _, _ in
                if let m = match, m.numberOfRanges > 1,
                   let r = Range(m.range(at: 1), in: prompt) {
                    types.insert(String(prompt[r]).lowercased())
                }
            }
        }
        return types
    }

    private func normalizeFileType(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ".", with: "")
    }

    private func safePatternMatches(_ pattern: String, _ text: String) -> Bool {
        guard !pattern.isEmpty else { return false }
        if pattern.contains("*") {
            let escaped = NSRegularExpression.escapedPattern(for: pattern).replacingOccurrences(of: "\\*", with: ".*")
            return (try? NSRegularExpression(pattern: escaped, options: .caseInsensitive))
                .map { $0.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil } ?? false
        }
        return text.localizedCaseInsensitiveContains(pattern)
    }
}
