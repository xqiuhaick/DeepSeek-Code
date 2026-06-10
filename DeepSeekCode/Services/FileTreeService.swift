import Foundation

// MARK: - Workspace file tree

struct FileTreeNode: Identifiable, Hashable {
    var id: String { path }
    var name: String
    var path: String
    var isDirectory: Bool
    var children: [FileTreeNode]?
}

enum FileTreeService {

    private static let skipNames: Set<String> = [
        ".git", "node_modules", "DerivedData", ".build", "Pods", ".DS_Store"
    ]

    static func buildTree(workspace: String?, maxDepth: Int = 4) -> [FileTreeNode] {
        guard let ws = workspace, !ws.isEmpty else { return [] }
        return listDirectory(at: ws, relativeTo: ws, depth: 0, maxDepth: maxDepth)
    }

    private static func listDirectory(at absolute: String, relativeTo root: String, depth: Int, maxDepth: Int) -> [FileTreeNode] {
        guard depth <= maxDepth,
              let entries = try? FileManager.default.contentsOfDirectory(atPath: absolute) else { return [] }
        return entries
            .filter { !skipNames.contains($0) && !$0.hasPrefix(".") }
            .sorted { a, b in
                let aPath = (absolute as NSString).appendingPathComponent(a)
                let bPath = (absolute as NSString).appendingPathComponent(b)
                var aDir: ObjCBool = false, bDir: ObjCBool = false
                FileManager.default.fileExists(atPath: aPath, isDirectory: &aDir)
                FileManager.default.fileExists(atPath: bPath, isDirectory: &bDir)
                if aDir.boolValue != bDir.boolValue { return aDir.boolValue }
                return a.localizedCaseInsensitiveCompare(b) == .orderedAscending
            }
            .compactMap { name -> FileTreeNode? in
                let abs = (absolute as NSString).appendingPathComponent(name)
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: abs, isDirectory: &isDir) else { return nil }
                let rel = abs.hasPrefix(root + "/") ? String(abs.dropFirst(root.count + 1)) : name
                var children: [FileTreeNode]?
                if isDir.boolValue, depth < maxDepth {
                    children = listDirectory(at: abs, relativeTo: root, depth: depth + 1, maxDepth: maxDepth)
                }
                return FileTreeNode(name: name, path: rel, isDirectory: isDir.boolValue, children: children)
            }
    }

    static func readPreview(path: String, workspace: String?, maxChars: Int = 50_000) -> String? {
        guard let ws = workspace else { return nil }
        let abs = (ws as NSString).appendingPathComponent(path)
        guard let text = try? String(contentsOfFile: abs, encoding: .utf8) else { return nil }
        if text.count > maxChars { return String(text.prefix(maxChars)) + "\n…" }
        return text
    }
}
