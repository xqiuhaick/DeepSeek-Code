import Foundation

// MARK: - Workspace path resolution
// Shared by ToolExecutor and unit tests. Resolves agent-supplied paths against the
// workspace root and enforces containment unless full access is granted.

enum WorkspacePathResolver {

  /// Resolve an agent-supplied path against the workspace, enforcing containment
  /// unless full access is granted.
  static func resolve(
    _ raw: String?,
    workspace: String?,
    permission: PermissionMode
  ) -> Result<String, ToolResult> {
    let rawPath = (raw ?? "").trimmingCharacters(in: .whitespaces)
    let expanded = (rawPath as NSString).expandingTildeInPath

    // Absolute paths are only allowed under full access.
    if expanded.hasPrefix("/") {
      if permission == .fullAccess { return .success(expanded) }
      // Fall through and treat as workspace-relative by stripping the leading slash.
    }

    guard let workspace, !workspace.isEmpty else {
      return .failure(ToolResult(
        success: false,
        llmText: "No workspace is set for this conversation. Ask the user to choose a workspace folder.",
        summary: "No workspace",
        detail: nil,
        diffText: nil
      ))
    }

    let base = URL(fileURLWithPath: workspace).standardizedFileURL
    let joined = base
      .appendingPathComponent(rawPath.hasPrefix("/") ? String(rawPath.dropFirst()) : rawPath)
      .standardizedFileURL

    if permission != .fullAccess {
      // Containment check. Compare on path boundaries so a sibling directory
      // whose name merely *starts with* the workspace name cannot escape.
      let basePrefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
      if joined.path != base.path && !joined.path.hasPrefix(basePrefix) {
        return .failure(ToolResult(
          success: false,
          llmText: "Blocked: path escapes the workspace (\(rawPath)).",
          summary: "Path blocked",
          detail: nil,
          diffText: nil
        ))
      }
    }
    return .success(joined.path)
  }
}
