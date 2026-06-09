import Foundation
import SwiftUI

@MainActor
final class AgentRunner {
    private let client = DeepSeekClient()

    func run(
        thread: ChatThread,
        appState: AppState,
        toolHost: ToolHost,
        readTracker: ReadTracker
    ) async {
        thread.isStreaming = true
        defer { thread.finaliseStream() }

        let settings = appState.agentSettings
        let turnID = thread.startTurn()

        // Anchor the triggering user message to this turn so the timeline (which is
        // projected from events) renders the user's bubble. Without an event carrying
        // its messageID, the user message would never appear once streaming begins.
        if let userMsg = thread.messages.last(where: { $0.role == .user }) {
            thread.appendEvent(RuntimeEvent(turnID: turnID, kind: .turnResumed, messageID: userMsg.id))
        }

        var step = 0

        while step < settings.maxSteps {
            if Task.isCancelled {
                thread.appendEvent(RuntimeEvent(turnID: turnID, kind: .turnInterrupted))
                return
            }
            step += 1

            let apiMessages = appState.buildAPIMessages(for: thread)
            let tools = appState.selectedModel.supportsTools ? AgentTools.specs : nil

            let assistant = ChatMessage(role: .assistant, content: "", isStreaming: true)
            thread.messages.append(assistant)
            thread.appendEvent(RuntimeEvent(turnID: turnID, kind: .assistantTextDelta, messageID: assistant.id, text: ""))

            var partials: [Int: (id: String, name: String, args: String)] = [:]
            var streamError: Error?

            let stream = client.stream(
                messages: apiMessages,
                model: appState.selectedModel,
                apiKey: appState.apiKey,
                baseURL: settings.baseURL,
                temperature: settings.temperature,
                maxTokens: settings.maxTokens,
                tools: tools,
                reasoningEffort: settings.reasoningEffort.rawValue
            )

            do {
                for try await event in stream {
                    if Task.isCancelled { break }
                    switch event {
                    case .text(let t):
                        assistant.content += t
                        thread.appendEvent(RuntimeEvent(
                            turnID: turnID,
                            kind: .assistantTextDelta,
                            messageID: assistant.id,
                            text: t
                        ))
                    case .reasoning(let r):
                        assistant.reasoning = (assistant.reasoning ?? "") + r
                        thread.appendEvent(RuntimeEvent(
                            turnID: turnID,
                            kind: .assistantReasoningDelta,
                            messageID: assistant.id,
                            text: r
                        ))
                    case .toolCall(let index, let id, let name, let frag):
                        var entry = partials[index] ?? (id: "", name: "", args: "")
                        if let id { entry.id = id }
                        if let name { entry.name = name }
                        if let frag { entry.args += frag }
                        partials[index] = entry
                    case .usage(let prompt, let completion, let cacheHit, let cacheMiss):
                        thread.recordUsage(prompt: prompt, completion: completion,
                                           cacheHit: cacheHit, cacheMiss: cacheMiss)
                        appState.usageStore.record(prompt: prompt, completion: completion,
                                                   cacheHit: cacheHit, cacheMiss: cacheMiss,
                                                   model: appState.selectedModel)
                        appState.persist()
                    case .finish:
                        break
                    }
                }
            } catch {
                streamError = error
            }

            assistant.isStreaming = false

            if let streamError {
                let prefix = assistant.content.isEmpty ? "" : "\n\n"
                assistant.content += "\(prefix)⚠️ \(streamError.localizedDescription)"
                thread.appendEvent(RuntimeEvent(
                    turnID: turnID,
                    kind: .turnCompleted,
                    messageID: assistant.id,
                    text: assistant.content,
                    success: false,
                    summary: streamError.localizedDescription
                ))
                return
            }
            if Task.isCancelled { return }

            let calls: [ToolCall] = partials
                .sorted { $0.key < $1.key }
                .compactMap { _, v in
                    guard !v.name.isEmpty else { return nil }
                    let id = v.id.isEmpty ? UUID().uuidString : v.id
                    return ToolCall(id: id, name: v.name, arguments: v.args.isEmpty ? "{}" : v.args)
                }

            if calls.isEmpty {
                thread.appendEvent(RuntimeEvent(
                    turnID: turnID,
                    kind: .turnCompleted,
                    messageID: assistant.id,
                    text: assistant.content,
                    success: true,
                    summary: assistant.content.isEmpty ? "No response" : String(assistant.content.prefix(120))
                ))
                // Compaction: trigger (Q1) flags the thread, apply (Q2) runs automatically,
                // both only between turns on the final answer so the cache prefix is never
                // busted mid-turn.
                appState.compactIfNeeded(thread)
                await performCompaction(thread: thread, appState: appState)
                return
            }

            assistant.toolCalls = calls

            for call in calls {
                if Task.isCancelled { return }

                let invocation = ToolInvocation(call: call)
                let toolMsg = ChatMessage(role: .tool, content: "", toolCallId: call.id)
                toolMsg.invocation = invocation
                thread.messages.append(toolMsg)

                thread.appendEvent(RuntimeEvent(
                    turnID: turnID,
                    kind: .toolCallStarted,
                    messageID: toolMsg.id,
                    toolCall: call,
                    toolCallID: call.id,
                    title: invocation.title,
                    summary: invocation.verb
                ))

                let policy = toolHost.policy(for: call, settings: settings,
                                             sessionAutoApprove: appState.sessionAutoApprovedKinds())

                // Plugin-layer gate: a disabled plugin or a tool set to "never" blocks the
                // call outright; "onRequest" forces an approval prompt.
                var pluginRequiresApproval = false
                if let kind = call.kind {
                    switch appState.pluginGate(for: kind) {
                    case .blocked(let reason):
                        invocation.status = .denied
                        toolMsg.content = "Blocked by plugin policy: \(reason)"
                        thread.appendEvent(RuntimeEvent(
                            turnID: turnID, kind: .toolFailed, messageID: toolMsg.id,
                            toolCall: call, toolCallID: call.id, success: false, summary: reason))
                        appState.recordPluginRun(kind: kind, success: false, summary: reason,
                                                 durationMs: nil, threadID: thread.id)
                        continue
                    case .requireApproval:
                        pluginRequiresApproval = true
                    case .allow:
                        break
                    }
                }

                if policy == .never {
                    invocation.status = .denied
                    toolMsg.content = "This tool is disabled by the current policy."
                    thread.appendEvent(RuntimeEvent(
                        turnID: turnID,
                        kind: .toolFailed,
                        messageID: toolMsg.id,
                        toolCall: call,
                        toolCallID: call.id,
                        success: false,
                        summary: "Disabled by policy"
                    ))
                    continue
                }
                if appState.requiresApproval(for: call) || pluginRequiresApproval {
                    invocation.status = .awaitingApproval
                    // Codex-style approval context: working dir, risk, new-vs-overwrite,
                    // workspace escape, and a pre-execution diff preview.
                    let info = ToolApproval.analyze(call, workspace: thread.workspacePath,
                                                    permission: settings.permissionMode)
                    thread.appendEvent(RuntimeEvent(
                        turnID: turnID,
                        kind: .approvalRequested,
                        messageID: toolMsg.id,
                        toolCall: call,
                        toolCallID: call.id,
                        text: call.arguments,
                        title: invocation.title,
                        summary: "Awaiting approval",
                        diffText: info.previewDiff,
                        metadata: info.metadataDict()
                    ))
                    let approved = await appState.requestApproval(invocation)
                    thread.appendEvent(RuntimeEvent(
                        turnID: turnID,
                        kind: .approvalResolved,
                        messageID: toolMsg.id,
                        toolCall: call,
                        toolCallID: call.id,
                        title: invocation.title,
                        success: approved
                    ))
                    if !approved {
                        invocation.status = .denied
                        toolMsg.content = "The user denied this tool call."
                        continue
                    }
                }

                invocation.status = .running

                // update_plan mutates main-actor thread state, so it is handled
                // here rather than in the off-main ToolExecutor.
                if call.kind == .updatePlan {
                    let result = appState.applyUpdatePlan(call, thread: thread)
                    invocation.apply(result)
                    toolMsg.content = result.llmText
                    thread.appendEvent(RuntimeEvent(
                        turnID: turnID,
                        kind: result.success ? .toolCompleted : .toolFailed,
                        messageID: toolMsg.id,
                        toolCall: call,
                        toolCallID: call.id,
                        success: result.success,
                        summary: result.summary,
                        detail: result.detail,
                        diffText: result.diffText
                    ))
                    appState.recordToolOutcome(call: call, result: result, thread: thread, turnID: turnID)
                    continue
                }

                let context = ToolExecutionContext(
                    turnID: turnID,
                    threadID: thread.id,
                    workspacePath: thread.workspacePath,
                    permission: settings.permissionMode,
                    readTracker: readTracker,
                    commandTimeout: settings.commandTimeout
                )

                if call.kind == .runCommand {
                    invocation.expanded = true
                    var finalResult: ToolResult?
                    for await update in toolHost.stream(call, context: context) {
                        if Task.isCancelled { break }
                        switch update {
                        case .started:
                            continue
                        case .outputDelta(let text):
                            invocation.liveOutput += text
                            thread.appendEvent(RuntimeEvent(
                                turnID: turnID,
                                kind: .toolOutputDelta,
                                messageID: toolMsg.id,
                                toolCall: call,
                                toolCallID: call.id,
                                text: text,
                                liveOutput: text
                            ))
                        case .completed(let result):
                            finalResult = result
                            thread.appendEvent(RuntimeEvent(
                                turnID: turnID,
                                kind: result.success ? .toolCompleted : .toolFailed,
                                messageID: toolMsg.id,
                                toolCall: call,
                                toolCallID: call.id,
                                success: result.success,
                                summary: result.summary,
                                detail: result.detail,
                                diffText: result.diffText
                            ))
                        }
                    }
                    withAnimation(.easeOut(duration: 0.2)) { invocation.expanded = false }
                    let result = finalResult ?? ToolResult(success: false, llmText: "命令未返回结果。",
                                                           summary: "无结果", detail: nil, diffText: nil)
                    invocation.apply(result)
                    toolMsg.content = result.llmText
                    appState.recordToolOutcome(call: call, result: result, thread: thread, turnID: turnID)
                } else {
                    let result = await toolHost.execute(call, context: context)
                    invocation.apply(result)
                    toolMsg.content = result.llmText
                    thread.appendEvent(RuntimeEvent(
                        turnID: turnID,
                        kind: result.success ? .toolCompleted : .toolFailed,
                        messageID: toolMsg.id,
                        toolCall: call,
                        toolCallID: call.id,
                        success: result.success,
                        summary: result.summary,
                        detail: result.detail,
                        diffText: result.diffText
                    ))
                    appState.recordToolOutcome(call: call, result: result, thread: thread, turnID: turnID)
                }
            }
        }

        let note = ChatMessage(
            role: .assistant,
            content: "⚠️ 已达到最大 \(settings.maxSteps) 步上限。如需继续请再发一条消息。"
        )
        thread.messages.append(note)
        thread.appendEvent(RuntimeEvent(
            turnID: turnID,
            kind: .turnCompleted,
            messageID: note.id,
            text: note.content,
            success: false,
            summary: "Max steps reached"
        ))
    }

    /// Q2 apply step. When the trigger has flagged the thread, fold the aged history (and any
    /// prior summary) into one frozen summary and advance the tail boundary. The UI `messages`
    /// are left intact; only the API context shrinks. Runs only between turns. On any failure the
    /// thread is left unchanged and the attempt simply retries after the next turn.
    private func performCompaction(thread: ChatThread, appState: AppState) async {
        guard thread.isCompactionDue else { return }
        thread.isCompactionDue = false

        guard let boundary = appState.compactionBoundary(for: thread) else { return }
        let settings = appState.agentSettings
        let folding = thread.messages[max(thread.compactedThroughIndex, 0)..<boundary]
        guard !folding.isEmpty else { return }

        let messages = appState.buildCompactionMessages(
            folding: folding,
            priorSummary: thread.compactionSummary,
            mode: thread.mode)

        thread.isCompacting = true
        defer { thread.isCompacting = false }

        var summary = ""
        do {
            let stream = client.stream(
                messages: messages,
                model: appState.selectedModel,
                apiKey: appState.apiKey,
                baseURL: settings.baseURL,
                temperature: 0.2,
                maxTokens: settings.maxTokens,
                tools: nil
            )
            for try await event in stream {
                if case .text(let fragment) = event { summary += fragment }
            }
        } catch {
            return  // leave the thread unchanged; will retry after the next turn
        }

        let trimmed = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        thread.compactionSummary = trimmed
        thread.compactedThroughIndex = boundary
        appState.persist()
    }
}
