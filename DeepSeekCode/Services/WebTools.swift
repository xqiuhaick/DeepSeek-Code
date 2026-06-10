import Foundation

// MARK: - Web fetch / search tools

enum WebTools {

    static func fetch(urlString: String, maxChars: Int = 20_000) async -> ToolResult {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return ToolResult(success: false, llmText: "Invalid URL: \(urlString)",
                              summary: "无效 URL", detail: nil, diffText: nil)
        }
        do {
            var request = URLRequest(url: url, timeoutInterval: 30)
            request.setValue("DeepSeekCode/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return ToolResult(success: false, llmText: "No HTTP response",
                                  summary: "无响应", detail: nil, diffText: nil)
            }
            let mime = http.value(forHTTPHeaderField: "Content-Type") ?? ""
            let text: String
            if mime.contains("json") || mime.contains("text") || mime.contains("html") || mime.contains("xml") {
                text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
            } else {
                text = "[Binary content, \(data.count) bytes, type: \(mime)]"
            }
            let compressed = TokenEconomy.compressToolResult(text, maxChars: maxChars)
            let summary = "Fetched \(url.host ?? urlString) · HTTP \(http.statusCode)"
            return ToolResult(success: http.statusCode < 400, llmText: compressed,
                              summary: summary, detail: "Status \(http.statusCode)", diffText: nil)
        } catch {
            return ToolResult(success: false, llmText: "Fetch failed: \(error.localizedDescription)",
                              summary: "抓取失败", detail: nil, diffText: nil)
        }
    }

    /// Lightweight search via DuckDuckGo HTML (no API key required).
    static func search(query: String, maxResults: Int = 8) async -> ToolResult {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return ToolResult(success: false, llmText: "Missing query.",
                              summary: "缺少查询", detail: nil, diffText: nil)
        }
        guard let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://html.duckduckgo.com/html/?q=\(encoded)") else {
            return ToolResult(success: false, llmText: "Invalid query.",
                              summary: "无效查询", detail: nil, diffText: nil)
        }
        do {
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("DeepSeekCode/1.0", forHTTPHeaderField: "User-Agent")
            let (data, _) = try await URLSession.shared.data(for: request)
            let html = String(data: data, encoding: .utf8) ?? ""
            let results = parseDDGResults(html, limit: maxResults)
            if results.isEmpty {
                return ToolResult(success: true, llmText: "No results found for: \(trimmed)",
                                  summary: "无结果", detail: nil, diffText: nil)
            }
            let text = results.enumerated().map { i, r in
                "\(i + 1). \(r.title)\n   \(r.url)\n   \(r.snippet)"
            }.joined(separator: "\n\n")
            return ToolResult(success: true, llmText: text,
                              summary: "Search · \(results.count) results", detail: nil, diffText: nil)
        } catch {
            return ToolResult(success: false, llmText: "Search failed: \(error.localizedDescription)",
                              summary: "搜索失败", detail: nil, diffText: nil)
        }
    }

    private struct SearchHit {
        let title: String
        let url: String
        let snippet: String
    }

    private static func parseDDGResults(_ html: String, limit: Int) -> [SearchHit] {
        var hits: [SearchHit] = []
        let pattern = #"<a rel="nofollow" class="result__a" href="([^"]+)"[^>]*>([^<]+)</a>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for m in matches.prefix(limit) {
            guard m.numberOfRanges >= 3 else { continue }
            var url = ns.substring(with: m.range(at: 1))
            let title = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            if url.hasPrefix("//duckduckgo.com/l/?uddg="),
               let decoded = url.components(separatedBy: "uddg=").last?
                .removingPercentEncoding {
                url = decoded
            }
            hits.append(SearchHit(title: title, url: url, snippet: ""))
        }
        return hits
    }
}
