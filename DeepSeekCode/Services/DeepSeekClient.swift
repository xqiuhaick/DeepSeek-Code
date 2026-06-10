import Foundation

// MARK: - Model

enum DeepSeekModel: String, CaseIterable, Identifiable {
    case flash     = "deepseek-v4-flash"
    case pro       = "deepseek-v4-pro"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .flash:    return "DeepSeek V4 Flash"
        case .pro:      return "DeepSeek V4 Pro"
        }
    }

    /// Short label for the composer model picker.
    var shortDisplayName: String {
        switch self {
        case .flash: return "v4-flash"
        case .pro:   return "v4-pro"
        }
    }

    var description: String {
        switch self {
        case .flash:    return "Fast, supports tools — best for agentic coding"
        case .pro:      return "Deeper reasoning — chat only, no tool calls"
        }
    }

    /// Reasoner does not support function calling; only Chat runs the agent tools.
    var supportsTools: Bool { self == .flash }
}

// MARK: - Errors

enum DeepSeekError: LocalizedError, Sendable {
    case noAPIKey
    case httpError(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "No API key configured. Add your DeepSeek API key in Settings (⌘,)."
        case .httpError(let code, let body):
            return "API error \(code): \(body)"
        case .invalidResponse:
            return "Received an unexpected response from the DeepSeek API."
        }
    }
}

// MARK: - Wire types (Sendable, decoupled from @MainActor models)

struct APIToolCall: Sendable {
    let id: String
    let name: String
    let arguments: String
}

/// A message in the exact shape the API expects.
struct APIMessage: Sendable {
    var role: String
    var content: String?
    var toolCalls: [APIToolCall]?
    var toolCallId: String?
    /// data: URLs for image parts (multimodal user messages).
    var imageURLs: [String]?

    func toDict() -> [String: Any] {
        var dict: [String: Any] = ["role": role]

        // Multimodal content: text + images as content parts.
        if let imageURLs, !imageURLs.isEmpty {
            var parts: [[String: Any]] = []
            if let content, !content.isEmpty {
                parts.append(["type": "text", "text": content])
            }
            for url in imageURLs {
                parts.append(["type": "image_url", "image_url": ["url": url]])
            }
            dict["content"] = parts
            if let toolCalls, !toolCalls.isEmpty {
                dict["tool_calls"] = toolCalls.map { tc in
                    ["id": tc.id, "type": "function", "function": ["name": tc.name, "arguments": tc.arguments]] as [String: Any]
                }
            }
            if let toolCallId { dict["tool_call_id"] = toolCallId }
            return dict
        }

        // Assistant tool-call messages may have null content.
        dict["content"] = content ?? (toolCalls != nil ? NSNull() : "")
        if let toolCalls, !toolCalls.isEmpty {
            dict["tool_calls"] = toolCalls.map { tc in
                [
                    "id": tc.id,
                    "type": "function",
                    "function": ["name": tc.name, "arguments": tc.arguments]
                ] as [String: Any]
            }
        }
        if let toolCallId { dict["tool_call_id"] = toolCallId }
        return dict
    }
}

/// One streamed event from a completion.
enum StreamEvent: Sendable {
    case text(String)
    case reasoning(String)
    case toolCall(index: Int, id: String?, name: String?, argumentFragment: String?)
    case usage(prompt: Int, completion: Int, cacheHit: Int, cacheMiss: Int)
    case finish(reason: String?)
}

// MARK: - Client

struct DeepSeekClient {

    /// Assemble the URLRequest. Non-Sendable JSON values stay confined here.
    private static func buildRequest(
        messages: [APIMessage],
        model: DeepSeekModel,
        apiKey: String,
        baseURL: String,
        temperature: Double,
        maxTokens: Int,
        tools: [[String: Any]]?,
        reasoningEffort: String?
    ) -> Result<URLRequest, DeepSeekError> {
        guard !apiKey.isEmpty else { return .failure(.noAPIKey) }

        let root = URL(string: baseURL) ?? URL(string: "https://api.deepseek.com")!
        let url = root.appendingPathComponent("chat/completions")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 300

        var body: [String: Any] = [
            "model": model.rawValue,
            "messages": messages.map { $0.toDict() },
            "stream": true,
            "stream_options": ["include_usage": true],
            "max_tokens": maxTokens
        ]
        if model != .pro { body["temperature"] = temperature }
        if let tools, !tools.isEmpty, model.supportsTools {
            body["tools"] = tools
            body["tool_choice"] = "auto"
        }
        // Thinking effort only applies to the reasoner model.
        if model == .pro, let reasoningEffort, !reasoningEffort.isEmpty {
            body["reasoning_effort"] = reasoningEffort
        }

        do {
            // .sortedKeys makes serialization deterministic: the tool schemas and message dicts
            // (Swift dictionaries have nondeterministic key order) emit byte-identically on every
            // request, so the prefix stays stable for DeepSeek's context cache. Array/message order
            // is preserved — only object key order is normalized.
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
            return .success(request)
        } catch {
            return .failure(.invalidResponse)
        }
    }

    /// Stream a chat/agent completion. Returns an async sequence of events.
    func stream(
        messages: [APIMessage],
        model: DeepSeekModel,
        apiKey: String,
        baseURL: String,
        temperature: Double,
        maxTokens: Int,
        tools: [[String: Any]]?,
        reasoningEffort: String? = nil
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        // Build the request synchronously here so the @Sendable stream closure only
        // captures Sendable values (URLRequest / DeepSeekError), not [[String: Any]].
        let built: Result<URLRequest, DeepSeekError> = Self.buildRequest(
            messages: messages, model: model, apiKey: apiKey, baseURL: baseURL,
            temperature: temperature, maxTokens: maxTokens, tools: tools,
            reasoningEffort: reasoningEffort)

        return AsyncThrowingStream { continuation in
            let request: URLRequest
            switch built {
            case .failure(let error):
                continuation.finish(throwing: error)
                return
            case .success(let req):
                request = req
            }

            let task = Task {
                do {
                    let (bytes, response) = try await URLSession.shared.bytes(for: request)

                    if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                        var bodyText = ""
                        for try await line in bytes.lines {
                            bodyText += line
                            if bodyText.count > 800 { break }
                        }
                        throw DeepSeekError.httpError(http.statusCode, bodyText)
                    }

                    for try await line in bytes.lines {
                        if Task.isCancelled { break }
                        guard line.hasPrefix("data: ") else { continue }
                        let payload = String(line.dropFirst(6))
                        if payload.trimmingCharacters(in: .whitespaces) == "[DONE]" { break }
                        guard
                            let data = payload.data(using: .utf8),
                            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
                        else { continue }

                        if let usage = json["usage"] as? [String: Any] {
                            let prompt = usage["prompt_tokens"] as? Int ?? 0
                            let completion = usage["completion_tokens"] as? Int ?? 0
                            let hit = usage["prompt_cache_hit_tokens"] as? Int ?? 0
                            let miss = usage["prompt_cache_miss_tokens"] as? Int ?? (prompt - hit)
                            continuation.yield(.usage(prompt: prompt, completion: completion,
                                                      cacheHit: hit, cacheMiss: max(0, miss)))
                        }

                        guard
                            let choices = json["choices"] as? [[String: Any]],
                            let choice = choices.first
                        else { continue }

                        if let delta = choice["delta"] as? [String: Any] {
                            if let text = delta["content"] as? String, !text.isEmpty {
                                continuation.yield(.text(text))
                            }
                            if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
                                continuation.yield(.reasoning(reasoning))
                            }
                            if let toolCalls = delta["tool_calls"] as? [[String: Any]] {
                                for tc in toolCalls {
                                    let index = tc["index"] as? Int ?? 0
                                    let id = tc["id"] as? String
                                    let fn = tc["function"] as? [String: Any]
                                    continuation.yield(.toolCall(
                                        index: index,
                                        id: id,
                                        name: fn?["name"] as? String,
                                        argumentFragment: fn?["arguments"] as? String))
                                }
                            }
                        }
                        if let reason = choice["finish_reason"] as? String {
                            continuation.yield(.finish(reason: reason))
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
