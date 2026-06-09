import Foundation

// MARK: - File change (change-review model)
// A single successful write/edit recorded so the user can review, accept, undo,
// or open what the agent touched. Persisted with the thread so the "本轮变更"
// panel survives relaunches. Content is stored to make undo possible.

enum ChangeStatus: String, Codable, Hashable {
    case pending     // applied to disk, not yet reviewed
    case accepted    // user explicitly kept it
    case reverted    // user undid it (oldContent written back / created file removed)

    var label: String {
        switch self {
        case .pending:  return "待审查"
        case .accepted: return "已接受"
        case .reverted: return "已撤销"
        }
    }
}

/// One recorded file mutation. `path` is workspace-relative for display; `absolutePath`
/// is what undo / open operate on.
struct FileChange: Identifiable, Codable, Hashable {
    var id: UUID = UUID()
    var path: String
    var absolutePath: String
    var turnID: UUID
    var turnIndex: Int
    var kind: FileChangeKind
    /// File content before this operation (nil for a freshly created file).
    var oldContent: String?
    /// File content after this operation.
    var newContent: String?
    var diffText: String
    var additions: Int
    var deletions: Int
    var timestamp: Date = Date()
    var status: ChangeStatus = .pending

    var fileName: String { (path as NSString).lastPathComponent }
}
