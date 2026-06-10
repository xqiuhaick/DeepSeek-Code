import Foundation

// MARK: - Tool executor
// Runs filesystem / shell tools against a workspace. Pure & off-main so the UI
// stays responsive. The `update_plan` tool is handled by AgentRunner instead,
// since it mutates main-actor state.

enum ToolExecutor {

    /// Execute one tool call. `nonisolated` async so it runs off the main actor.
    static func execute(
        _ call: ToolCall,
        workspace: String?,
        permission: PermissionMode,
        commandTimeout: TimeInterval = 120,
        threadID: UUID? = nil,
        computerUseTimeout: TimeInterval = 300,
        openclawAgentID: String = "main"
    ) async -> ToolResult {
        guard let kind = call.kind else {
            return ToolResult(success: false, llmText: "Unknown tool: \(call.name)",
                              summary: "Unknown tool", detail: nil, diffText: nil)
        }

        // Read-only mode blocks mutating tools outright.
        if permission == .readOnly, kind.isMutating {
            let msg = "Blocked: permission mode is read-only. Cannot run \(kind.rawValue)."
            return ToolResult(success: false, llmText: msg, summary: "Blocked (read-only)", detail: nil, diffText: nil)
        }

        switch kind {
        case .readFile:   return readFile(call, workspace: workspace, permission: permission)
        case .writeFile:  return writeFile(call, workspace: workspace, permission: permission)
        case .editFile:   return editFile(call, workspace: workspace, permission: permission)
        case .listDir:    return listDir(call, workspace: workspace, permission: permission)
        case .grep:       return grep(call, workspace: workspace, permission: permission)
        case .runCommand: return await runCommand(call, workspace: workspace, timeout: commandTimeout)
        case .computerUse:
            return await computerUse(
                call,
                threadID: threadID,
                timeout: computerUseTimeout,
                agentID: openclawAgentID
            )
        case .webFetch:
            guard let url = call.string("url") else {
                return ToolResult(success: false, llmText: "Missing url.", summary: "缺少 URL", detail: nil, diffText: nil)
            }
            return await WebTools.fetch(urlString: url)
        case .webSearch:
            guard let query = call.string("query") else {
                return ToolResult(success: false, llmText: "Missing query.", summary: "缺少查询", detail: nil, diffText: nil)
            }
            return await WebTools.search(query: query)
        case .updatePlan:
            return ToolResult(success: true, llmText: "Plan updated.", summary: "Plan updated", detail: nil, diffText: nil)
        }
    }

    /// Execute MCP dynamic tool (name format: mcp_<server>_<tool>).
    static func executeMCP(_ call: ToolCall, workspace: String? = nil) async -> ToolResult {
        let name = call.name
        guard name.hasPrefix("mcp_") else {
            return ToolResult(success: false, llmText: "Not an MCP tool: \(name)",
                              summary: "非 MCP 工具", detail: nil, diffText: nil)
        }
        let (serverName, toolName): (String, String)
        if let resolved = await MCPService.shared.resolveMCPTool(apiName: name) {
            (serverName, toolName) = resolved
        } else {
            let rest = String(name.dropFirst(4))
            guard let sep = rest.firstIndex(of: "_") else {
                return ToolResult(success: false, llmText: "Invalid MCP tool name: \(name)",
                                  summary: "无效 MCP 名称", detail: nil, diffText: nil)
            }
            serverName = String(rest[..<sep])
            toolName = String(rest[rest.index(after: sep)...])
        }
        var args: [String: Any] = call.argumentDict
        if let input = call.string("input"),
           let data = input.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            args = parsed
        }
        return await MCPService.shared.callTool(
            serverName: serverName, toolName: toolName, arguments: args, workspace: workspace
        )
    }

    // MARK: computer_use

    private static func computerUse(
        _ call: ToolCall,
        threadID: UUID?,
        timeout: TimeInterval,
        agentID: String
    ) async -> ToolResult {
        guard let task = call.string("task"), !task.isEmpty else {
            return ToolResult(success: false, llmText: "Missing task.",
                              summary: "无任务", detail: nil, diffText: nil)
        }
        guard let threadID else {
            return ToolResult(success: false, llmText: "Internal error: missing thread id.",
                              summary: "内部错误", detail: nil, diffText: nil)
        }
        let result = await OpenClawService.runComputerUse(
            task: task,
            threadID: threadID,
            agentID: agentID,
            timeout: timeout
        )
        let summary = result.success
            ? "Computer use · \(result.durationMs.map { "\($0)ms" } ?? "done")"
            : "Computer use failed"
        return ToolResult(
            success: result.success,
            llmText: result.text,
            summary: summary,
            detail: result.detail,
            diffText: nil,
            durationMs: result.durationMs
        )
    }

    // MARK: Path resolution

    private static func resolve(_ raw: String?, workspace: String?, permission: PermissionMode) -> Result<String, ToolResult> {
        WorkspacePathResolver.resolve(raw, workspace: workspace, permission: permission)
    }

    // MARK: read_file

    private static func readFile(_ call: ToolCall, workspace: String?, permission: PermissionMode) -> ToolResult {
        switch resolve(call.string("path"), workspace: workspace, permission: permission) {
        case .failure(let r): return r
        case .success(let path):
            guard let content = try? String(contentsOfFile: path, encoding: .utf8) else {
                return ToolResult(success: false, llmText: "Could not read file: \(path)",
                                  summary: "Read failed", detail: nil, diffText: nil)
            }
            let numbered = content
                .components(separatedBy: "\n")
                .enumerated()
                .map { "\($0.offset + 1)\t\($0.element)" }
                .joined(separator: "\n")
            let lineCount = content.components(separatedBy: "\n").count
            return ToolResult(success: true,
                              llmText: numbered,
                              summary: "\(lineCount) lines",
                              detail: content,
                              diffText: nil,
                              resolvedPath: path)
        }
    }

    // MARK: write_file

    private static func writeFile(_ call: ToolCall, workspace: String?, permission: PermissionMode) -> ToolResult {
        switch resolve(call.string("path"), workspace: workspace, permission: permission) {
        case .failure(let r): return r
        case .success(let path):
            let newContent = call.string("content") ?? ""
            let existed = FileManager.default.fileExists(atPath: path)
            let old = existed ? (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" : ""
            do {
                let dir = (path as NSString).deletingLastPathComponent
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                try newContent.write(toFile: path, atomically: true, encoding: .utf8)
            } catch {
                return ToolResult(success: false, llmText: "Write failed: \(error.localizedDescription)",
                                  summary: "Write failed", detail: nil, diffText: nil)
            }
            let diff = unifiedDiff(old: old, new: newContent)
            let counts = diffCounts(diff)
            let verb = existed ? "Overwrote" : "Created"
            return ToolResult(success: true,
                              llmText: "\(verb) \((path as NSString).lastPathComponent) (\(newContent.components(separatedBy: "\n").count) lines).",
                              summary: "\(verb) · \(newContent.components(separatedBy: "\n").count) lines",
                              detail: nil,
                              diffText: diff,
                              resolvedPath: path,
                              changeKind: existed ? .modified : .created,
                              oldContent: existed ? old : nil,
                              newContent: newContent,
                              additions: counts.add,
                              deletions: counts.remove)
        }
    }

    // MARK: edit_file

    private static func editFile(_ call: ToolCall, workspace: String?, permission: PermissionMode) -> ToolResult {
        switch resolve(call.string("path"), workspace: workspace, permission: permission) {
        case .failure(let r): return r
        case .success(let path):
            guard let old = try? String(contentsOfFile: path, encoding: .utf8) else {
                return ToolResult(success: false, llmText: "Could not read file to edit: \(path)",
                                  summary: "Edit failed", detail: nil, diffText: nil)
            }
            let target = call.string("old_string") ?? ""
            let replacement = call.string("new_string") ?? ""
            guard !target.isEmpty else {
                return ToolResult(success: false, llmText: "old_string was empty.",
                                  summary: "Edit failed", detail: nil, diffText: nil)
            }
            let occurrences = old.components(separatedBy: target).count - 1
            if occurrences == 0 {
                return ToolResult(success: false, llmText: "old_string not found in file. The file was not changed.",
                                  summary: "No match", detail: nil, diffText: nil)
            }
            if occurrences > 1 {
                return ToolResult(success: false,
                                  llmText: "old_string matched \(occurrences) times; it must be unique. Add more surrounding context.",
                                  summary: "Ambiguous match", detail: nil, diffText: nil)
            }
            let updated = old.replacingOccurrences(of: target, with: replacement)
            do {
                try updated.write(toFile: path, atomically: true, encoding: .utf8)
            } catch {
                return ToolResult(success: false, llmText: "Edit write failed: \(error.localizedDescription)",
                                  summary: "Edit failed", detail: nil, diffText: nil)
            }
            let diff = unifiedDiff(old: old, new: updated)
            let counts = diffCounts(diff)
            return ToolResult(success: true,
                              llmText: "Edited \((path as NSString).lastPathComponent).",
                              summary: "Edited \((path as NSString).lastPathComponent)",
                              detail: nil,
                              diffText: diff,
                              resolvedPath: path,
                              changeKind: .modified,
                              oldContent: old,
                              newContent: updated,
                              additions: counts.add,
                              deletions: counts.remove)
        }
    }

    // MARK: list_dir

    private static func listDir(_ call: ToolCall, workspace: String?, permission: PermissionMode) -> ToolResult {
        let raw = call.string("path") ?? "."
        switch resolve(raw == "." ? "" : raw, workspace: workspace, permission: permission) {
        case .failure(let r): return r
        case .success(let path):
            let fm = FileManager.default
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
                return ToolResult(success: false, llmText: "Not a directory: \(path)",
                                  summary: "Not a directory", detail: nil, diffText: nil)
            }
            guard let entries = try? fm.contentsOfDirectory(atPath: path) else {
                return ToolResult(success: false, llmText: "Could not list: \(path)",
                                  summary: "List failed", detail: nil, diffText: nil)
            }
            let listed = entries.sorted().map { name -> String in
                var sub: ObjCBool = false
                fm.fileExists(atPath: (path as NSString).appendingPathComponent(name), isDirectory: &sub)
                return sub.boolValue ? "\(name)/" : name
            }
            let text = listed.isEmpty ? "(empty directory)" : listed.joined(separator: "\n")
            return ToolResult(success: true, llmText: text, summary: "\(listed.count) entries",
                              detail: text, diffText: nil, resolvedPath: path)
        }
    }

    // MARK: grep

    private static func grep(_ call: ToolCall, workspace: String?, permission: PermissionMode) -> ToolResult {
        guard let pattern = call.string("pattern"), !pattern.isEmpty else {
            return ToolResult(success: false, llmText: "Missing search pattern.",
                              summary: "No pattern", detail: nil, diffText: nil)
        }
        let scope = call.string("path")
        let basePath: String
        switch resolve(scope ?? "", workspace: workspace, permission: permission) {
        case .failure(let r): return r
        case .success(let p): basePath = p
        }
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return ToolResult(success: false, llmText: "Invalid regular expression: \(pattern)",
                              summary: "Bad regex", detail: nil, diffText: nil)
        }
        var matches: [String] = []
        var structured: [GrepMatch] = []
        let fm = FileManager.default
        var isDir: ObjCBool = false
        fm.fileExists(atPath: basePath, isDirectory: &isDir)

        func scan(file: String) {
            guard let content = try? String(contentsOfFile: file, encoding: .utf8) else { return }
            let rel = workspace.map { file.replacingOccurrences(of: $0 + "/", with: "") } ?? file
            for (i, line) in content.components(separatedBy: "\n").enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                if regex.firstMatch(in: line, range: range) != nil {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    matches.append("\(rel):\(i + 1): \(trimmed)")
                    structured.append(GrepMatch(path: rel, line: i + 1, text: trimmed))
                    if matches.count >= 200 { return }
                }
            }
        }

        if isDir.boolValue {
            if let en = fm.enumerator(atPath: basePath) {
                for case let name as String in en {
                    if matches.count >= 200 { break }
                    let full = (basePath as NSString).appendingPathComponent(name)
                    var sub: ObjCBool = false
                    fm.fileExists(atPath: full, isDirectory: &sub)
                    if name.hasPrefix(".git/") || name.contains("/.git/") || name.contains("node_modules") { continue }
                    if !sub.boolValue { scan(file: full) }
                }
            }
        } else {
            scan(file: basePath)
        }

        if matches.isEmpty {
            return ToolResult(success: true, llmText: "No matches found.", summary: "0 matches", detail: nil, diffText: nil)
        }
        let text = matches.joined(separator: "\n")
        return ToolResult(success: true, llmText: text, summary: "\(matches.count) matches",
                          detail: text, diffText: nil, grepMatches: structured)
    }

    // MARK: run_command

    /// Thread-safe one-shot flag used to signal a timeout across queues.
    private final class TimeoutFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        func set() { lock.lock(); value = true; lock.unlock() }
        func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
    }

    /// Schedules a timeout that, if `process` is still running when it fires,
    /// marks the flag and escalates SIGTERM → SIGKILL so a hung command can't
    /// stall the turn. Wrapped in a Sendable type so @Sendable handlers can cancel it.
    private final class TimeoutScheduler: @unchecked Sendable {
        private let lock = NSLock()
        private var workItem: DispatchWorkItem?

        init(process: Process, flag: TimeoutFlag) {
            let item = DispatchWorkItem {
                guard process.isRunning else { return }
                flag.set()
                process.terminate()   // SIGTERM
                DispatchQueue.global().asyncAfter(deadline: .now() + 2) {
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                }
            }
            workItem = item
        }

        func schedule(after delay: TimeInterval) {
            lock.lock()
            let item = workItem
            lock.unlock()
            guard let item else { return }
            DispatchQueue.global().asyncAfter(deadline: .now() + delay, execute: item)
        }

        func cancel() {
            lock.lock()
            workItem?.cancel()
            workItem = nil
            lock.unlock()
        }
    }

    private static func runCommand(_ call: ToolCall, workspace: String?, timeout: TimeInterval) async -> ToolResult {
        guard let command = call.string("command"), !command.isEmpty else {
            return ToolResult(success: false, llmText: "Missing command.", summary: "No command", detail: nil, diffText: nil)
        }
        let cwd = workspace ?? FileManager.default.homeDirectoryForCurrentUser.path

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = ["-l", "-c", command]
                process.currentDirectoryURL = URL(fileURLWithPath: cwd)
                process.standardInput = FileHandle.nullDevice   // never block on stdin
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe

                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: ToolResult(
                        success: false,
                        llmText: "Failed to launch command: \(error.localizedDescription)",
                        summary: "Launch failed", detail: nil, diffText: nil))
                    return
                }

                let timedOut = TimeoutFlag()
                let timeoutScheduler = TimeoutScheduler(process: process, flag: timedOut)
                if timeout > 0 {
                    timeoutScheduler.schedule(after: timeout)
                }

                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                timeoutScheduler.cancel()

                var output = String(data: data, encoding: .utf8) ?? ""
                if output.count > 16_000 {
                    output = String(output.prefix(16_000)) + "\n…(truncated)"
                }
                let didTimeout = timedOut.get()
                let code = process.terminationStatus
                let success = !didTimeout && code == 0
                let body = output.isEmpty ? "(no output)" : output
                let header = didTimeout
                    ? "$ \(command)\n[timed out after \(Int(timeout))s — terminated]"
                    : "$ \(command)\n[exit \(code)]"
                continuation.resume(returning: ToolResult(
                    success: success,
                    llmText: "\(header)\n\(body)",
                    summary: didTimeout ? "timed out (\(Int(timeout))s)" : (success ? "exit 0" : "exit \(code)"),
                    detail: body,
                    diffText: nil,
                    exitCode: code))
            }
        }
    }

    // MARK: run_command (streaming)

    enum RunEvent: Sendable {
        case chunk(String)
        case done(ToolResult)
    }

    /// Thread-safe text accumulator shared between the pipe reader and the
    /// termination handler.
    private final class OutputBox: @unchecked Sendable {
        private let lock = NSLock()
        private var text = ""
        func append(_ s: String) { lock.lock(); text += s; lock.unlock() }
        func value() -> String { lock.lock(); defer { lock.unlock() }; return text }
    }

    /// Run a command and stream its combined output live as it is produced.
    static func runCommandStream(_ call: ToolCall, workspace: String?, permission: PermissionMode, timeout: TimeInterval) -> AsyncStream<RunEvent> {
        AsyncStream { continuation in
            if permission == .readOnly {
                continuation.yield(.done(ToolResult(success: false,
                    llmText: "Blocked: permission mode is read-only. Cannot run commands.",
                    summary: "已拦截（只读）", detail: nil, diffText: nil)))
                continuation.finish(); return
            }
            guard let command = call.string("command"), !command.isEmpty else {
                continuation.yield(.done(ToolResult(success: false, llmText: "Missing command.",
                    summary: "无命令", detail: nil, diffText: nil)))
                continuation.finish(); return
            }
            let cwd = workspace ?? FileManager.default.homeDirectoryForCurrentUser.path
            let startedAt = Date()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = ["-l", "-c", command]
            process.currentDirectoryURL = URL(fileURLWithPath: cwd)
            process.standardInput = FileHandle.nullDevice   // never block on stdin
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            let box = OutputBox()
            let timedOut = TimeoutFlag()
            let timeoutScheduler = TimeoutScheduler(process: process, flag: timedOut)
            let handle = pipe.fileHandleForReading
            handle.readabilityHandler = { fh in
                let data = fh.availableData
                guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
                box.append(s)
                continuation.yield(.chunk(s))
            }

            process.terminationHandler = { proc in
                timeoutScheduler.cancel()
                handle.readabilityHandler = nil
                // Drain any bytes still buffered in the pipe after the process
                // exited; otherwise the tail of fast/short commands is lost.
                let remaining = handle.readDataToEndOfFile()
                if !remaining.isEmpty, let s = String(data: remaining, encoding: .utf8) {
                    box.append(s)
                    continuation.yield(.chunk(s))
                }
                var output = box.value()
                if output.count > 16_000 { output = String(output.prefix(16_000)) + "\n…(已截断)" }
                let didTimeout = timedOut.get()
                let code = proc.terminationStatus
                let success = !didTimeout && code == 0
                let body = output.isEmpty ? "(无输出)" : output
                let durationMs = Int(Date().timeIntervalSince(startedAt) * 1000)
                let header = didTimeout
                    ? "$ \(command)\n[超时 \(Int(timeout))s，已终止]"
                    : "$ \(command)\n[exit \(code)]"
                let result = ToolResult(
                    success: success,
                    llmText: "\(header)\n\(body)",
                    summary: didTimeout ? "超时 (\(Int(timeout))s)" : (success ? "exit 0" : "exit \(code)"),
                    detail: body, diffText: nil,
                    exitCode: code, durationMs: durationMs)
                continuation.yield(.done(result))
                continuation.finish()
            }

            do {
                try process.run()
            } catch {
                continuation.yield(.done(ToolResult(success: false,
                    llmText: "Failed to launch command: \(error.localizedDescription)",
                    summary: "启动失败", detail: nil, diffText: nil)))
                continuation.finish()
                return
            }

            if timeout > 0 {
                timeoutScheduler.schedule(after: timeout)
            }

            continuation.onTermination = { _ in
                timeoutScheduler.cancel()
                if process.isRunning { process.terminate() }
            }
        }
    }

    // MARK: Diff helper

    /// Count added / removed lines in a diff produced by `unifiedDiff`.
    static func diffCounts(_ diff: String) -> (add: Int, remove: Int) {
        var add = 0, remove = 0
        for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("+ ") { add += 1 }
            else if line.hasPrefix("- ") { remove += 1 }
        }
        return (add, remove)
    }

    /// Minimal line-based unified diff for display in tool cards.
    static func unifiedDiff(old: String, new: String) -> String {
        let oldLines = old.components(separatedBy: "\n")
        let newLines = new.components(separatedBy: "\n")
        // Simple LCS-free diff: show removed then added blocks where they differ.
        var out: [String] = []
        let maxLen = max(oldLines.count, newLines.count)
        var i = 0
        while i < maxLen {
            let o = i < oldLines.count ? oldLines[i] : nil
            let n = i < newLines.count ? newLines[i] : nil
            if o == n {
                // unchanged — include sparingly for context
                if let o { out.append("  \(o)") }
            } else {
                if let o { out.append("- \(o)") }
                if let n { out.append("+ \(n)") }
            }
            i += 1
        }
        return out.joined(separator: "\n")
    }
}
