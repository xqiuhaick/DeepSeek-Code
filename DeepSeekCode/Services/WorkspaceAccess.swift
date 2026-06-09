import AppKit

// MARK: - Workspace folder picking

enum WorkspaceAccess {

    /// Present a folder picker and return the chosen directory path.
    @MainActor
    static func pickFolder() -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose Workspace"
        panel.message = "Select the project folder the agent should work in."
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }

    /// Short display label for a workspace path (last component, ~-collapsed).
    static func label(for path: String?) -> String {
        guard let path, !path.isEmpty else { return "未选择工作区" }
        return (path as NSString).lastPathComponent
    }

    /// Current git branch for the workspace, read straight from `.git/HEAD`
    /// (no subprocess). Returns nil when the folder is not a git repo.
    static func gitBranch(for path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        let head = (path as NSString).appendingPathComponent(".git/HEAD")
        guard let raw = try? String(contentsOfFile: head, encoding: .utf8) else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ref:") {
            // e.g. "ref: refs/heads/main" → "main"
            return (trimmed as NSString).lastPathComponent
        }
        // Detached HEAD: show short SHA.
        return trimmed.isEmpty ? nil : String(trimmed.prefix(7))
    }

    /// Present an image picker and return the chosen image file URL.
    @MainActor
    static func pickImage() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.png, .jpeg, .image]
        panel.prompt = "添加图片"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Present a file picker constrained to (but not enforced within) the workspace.
    @MainActor
    static func pickFile(in workspace: String?) -> String? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "引用文件"
        if let workspace { panel.directoryURL = URL(fileURLWithPath: workspace) }
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return url.path
    }

    /// Relative file paths under the workspace, for @-mention autocompletion.
    static func listFiles(in workspace: String, limit: Int = 4000) -> [String] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(atPath: workspace) else { return [] }
        var files: [String] = []
        for case let name as String in enumerator {
            if name.contains("/.git/") || name.hasPrefix(".git/") || name.contains("node_modules")
                || name.contains("/.build/") || name.contains("DerivedData") { continue }
            var isDir: ObjCBool = false
            let full = (workspace as NSString).appendingPathComponent(name)
            fm.fileExists(atPath: full, isDirectory: &isDir)
            if !isDir.boolValue {
                files.append(name)
                if files.count >= limit { break }
            }
        }
        return files
    }
}
