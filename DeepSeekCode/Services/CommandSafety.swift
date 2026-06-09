import Foundation

// MARK: - Command risk classification

/// Risk tier for a shell command, used to decide whether `run_command` may
/// auto-run or must pause for explicit user approval.
enum CommandRisk {
    /// Recognised read-only / build-test command — safe to auto-run.
    case safe
    /// Not recognised. Treated as "ask" outside of fully-auto mode.
    case unknown
    /// Matches a known-destructive pattern — always requires approval.
    case dangerous
}

/// Conservative heuristic classifier. A command is `.safe` only when *every*
/// segment is a known read-only or build/test command; anything unrecognised is
/// `.unknown`; known-destructive patterns are `.dangerous` and win outright.
///
/// This is a guardrail, not a sandbox — it favours caution (unknown ⇒ ask) and
/// cannot catch every dangerous construction, so it is paired with, not a
/// replacement for, the permission mode and approval policy.
enum CommandSafety {

    static func classify(_ command: String?) -> CommandRisk {
        guard let raw = command?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .unknown
        }
        let lower = raw.lowercased()

        // 1) Destructive patterns win outright.
        for pattern in dangerousPatterns where lower.range(of: pattern, options: .regularExpression) != nil {
            return .dangerous
        }

        // 2) Every segment (split on shell operators) must be independently safe.
        let segments = raw
            .components(separatedBy: "\n")
            .flatMap { splitOperators($0) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !segments.isEmpty else { return .unknown }
        return segments.allSatisfy(isSafeSegment) ? .safe : .unknown
    }

    // MARK: Dangerous patterns (regex, matched on the lowercased whole command)

    private static let dangerousPatterns: [String] = [
        #"(^|[\s;&|(])rm\s"#,                        // rm ...
        #"(^|[\s;&|(])rmdir(\s|$)"#,
        #"(^|[\s;&|(])sudo(\s|$)"#,
        #"(^|[\s;&|(])dd\s"#,
        #"(^|[\s;&|(])mv\s"#,
        #"(^|[\s;&|(])chmod(\s|$)"#,
        #"(^|[\s;&|(])chown(\s|$)"#,
        #"(^|[\s;&|(])chgrp(\s|$)"#,
        #"(^|[\s;&|(])kill(all)?(\s|$)"#,
        #"(^|[\s;&|(])pkill(\s|$)"#,
        #"(^|[\s;&|(])shutdown(\s|$)"#,
        #"(^|[\s;&|(])reboot(\s|$)"#,
        #"(^|[\s;&|(])halt(\s|$)"#,
        #"(^|[\s;&|(])mkfs"#,
        #"(^|[\s;&|(])diskutil(\s|$)"#,
        #"(^|[\s;&|(])truncate(\s|$)"#,
        #"(^|[\s;&|(])eval\s"#,
        #"\|\s*(sudo\s+)?(sh|bash|zsh|fish)(\s|$)"#, // curl … | sh
        #":\s*\(\s*\)\s*\{"#,                         // fork bomb
        #"git\s+push"#,
        #"git\s+reset\s+--hard"#,
        #"git\s+clean"#,
        #"\bfind\b.*\s-delete"#,
        #"\bfind\b.*\s-exec"#,
        #"\bsed\b.*\s-i"#,
        #"(>>?|\btee\b)\s*(/|~|\.\.)"#,              // redirect / write outside cwd
        #"(brew|apt|apt-get|yum|port|npm|pip|pip3|gem)\s+(uninstall|remove|purge)"#,
        #"npm\s+publish"#,
    ]

    // MARK: Safe-segment recognition

    private static func isSafeSegment(_ segment: String) -> Bool {
        // Redirection and command substitution push a segment to "ask".
        if segment.contains(">") || segment.contains("`") || segment.contains("$(") { return false }

        let tokens = segment.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard let first = tokens.first else { return false }
        let cmd = (first as NSString).lastPathComponent   // tolerate /usr/bin/git etc.
        let second = tokens.count > 1 ? tokens[1] : ""

        if safeCommands.contains(cmd) { return true }

        switch cmd {
        case "git":       return safeGitSubcommands.contains(second)
        case "swift":     return ["build", "test", "run", "--version", "package"].contains(second)
        case "cargo":     return ["build", "test", "check", "run", "clippy", "fmt", "--version"].contains(second)
        case "go":        return ["build", "test", "run", "vet", "version"].contains(second)
        case "npm", "pnpm", "yarn", "bun":
                          return ["test", "run", "run-script", "ci", "build", "lint", "start", "--version"].contains(second)
        case "make", "xcodebuild", "cmake", "pytest", "jest", "tsc", "eslint", "rspec":
                          return true
        default:          return false
        }
    }

    private static let safeCommands: Set<String> = [
        "ls", "pwd", "cd", "echo", "cat", "head", "tail", "wc", "file", "stat",
        "which", "type", "whoami", "hostname", "uname", "date", "env", "printenv",
        "df", "du", "tree", "grep", "egrep", "fgrep", "rg", "ag", "sort", "uniq",
        "cut", "basename", "dirname", "realpath", "true", "false", "clear",
        "find", "diff", "cmp", "less", "more"
    ]

    private static let safeGitSubcommands: Set<String> = [
        "status", "diff", "log", "show", "branch", "remote", "fetch", "blame",
        "rev-parse", "describe", "ls-files", "shortlog", "whatchanged", "tag",
        "stash", "config", "for-each-ref", "cat-file", "reflog", "grep"
    ]

    /// Split one line on `&&`, `||`, `;`, and `|` so each command is checked.
    private static func splitOperators(_ line: String) -> [String] {
        var result: [String] = []
        var current = ""
        let chars = Array(line)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            let next = i + 1 < chars.count ? chars[i + 1] : nil
            if (c == "&" && next == "&") || (c == "|" && next == "|") {
                result.append(current); current = ""; i += 2; continue
            }
            if c == ";" || c == "|" || c == "&" {
                result.append(current); current = ""; i += 1; continue
            }
            current.append(c); i += 1
        }
        result.append(current)
        return result
    }
}
