import Foundation

// MARK: - GUI plan markdown files (.deepseekcode/plan/)

enum PlanFileService {
    static let planDirName = ".deepseekcode/plan"

    static func planDirectory(workspace: String?) -> URL? {
        guard let ws = workspace, !ws.isEmpty else { return nil }
        return URL(fileURLWithPath: ws).appendingPathComponent(planDirName, isDirectory: true)
    }

    static func defaultPlanPath(workspace: String?, threadId: UUID) -> String? {
        guard let dir = planDirectory(workspace: workspace) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("\(threadId.uuidString).md").path
    }

    static func read(workspace: String?, threadId: UUID) -> String {
        guard let path = defaultPlanPath(workspace: workspace, threadId: threadId),
              let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return ""
        }
        return text
    }

    @discardableResult
    static func write(_ markdown: String, workspace: String?, threadId: UUID) -> String? {
        guard let path = defaultPlanPath(workspace: workspace, threadId: threadId) else { return nil }
        try? markdown.write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    @MainActor
    static func syncFromTodos(_ todos: [TodoItem], workspace: String?, threadId: UUID) {
        guard !todos.isEmpty else { return }
        var md = "# 实现计划\n\n"
        for (i, t) in todos.enumerated() {
            let mark = t.status == .completed ? "x" : " "
            md += "\(i + 1). [\(mark)] \(t.title)\n"
        }
        write(md, workspace: workspace, threadId: threadId)
    }
}
