import Foundation

// MARK: - Git integration

struct GitBranch: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var isCurrent: Bool
}

enum GitService {

    static func currentBranch(workspace: String?) -> String? {
        guard let ws = workspace, !ws.isEmpty else { return nil }
        let head = (ws as NSString).appendingPathComponent(".git/HEAD")
        guard let content = try? String(contentsOfFile: head, encoding: .utf8) else { return nil }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ref: refs/heads/") {
            return String(trimmed.dropFirst("ref: refs/heads/".count))
        }
        return String(trimmed.prefix(7)) // detached HEAD
    }

    static func listBranches(workspace: String?) -> [GitBranch] {
        guard let ws = workspace, !ws.isEmpty else { return [] }
        let current = currentBranch(workspace: ws)
        guard let output = runGit(["branch", "--format=%(refname:short)"], in: ws) else { return [] }
        return output.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .map { GitBranch(name: $0, isCurrent: $0 == current) }
    }

    static func checkout(branch: String, workspace: String?) -> String? {
        guard let ws = workspace else { return "No workspace" }
        return runGit(["checkout", branch], in: ws) == nil ? "checkout failed" : nil
    }

    static func createBranch(_ name: String, workspace: String?) -> String? {
        guard let ws = workspace else { return "No workspace" }
        return runGit(["checkout", "-b", name], in: ws) == nil ? "create branch failed" : nil
    }

    static func diffUncommitted(workspace: String?, maxChars: Int = 30_000) -> String? {
        guard let ws = workspace else { return nil }
        guard let diff = runGit(["diff", "HEAD"], in: ws) else { return nil }
        return TokenEconomy.compressToolResult(diff, maxChars: maxChars)
    }

    @discardableResult
    private static func runGit(_ args: [String], in directory: String) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        proc.arguments = args
        proc.currentDirectoryURL = URL(fileURLWithPath: directory)
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            proc.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8) ?? ""
            return proc.terminationStatus == 0 ? text : nil
        } catch {
            return nil
        }
    }
}
