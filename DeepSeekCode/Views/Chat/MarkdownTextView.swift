import SwiftUI
import AppKit

// MARK: - Markdown Text View
// Lightweight Markdown renderer that handles:
//  • Headings (# ## ###)
//  • **Bold**, *italic*, ***bold-italic***, `inline code`, [links](url)
//  • Fenced code blocks ``` with copy button + lightweight syntax highlighting
//  • Unordered / ordered lists, nested by indentation
//  • Task lists ( - [ ] / - [x] )
//  • Blockquotes ( > ), nestable
//  • Tables ( | a | b | )
//  • Horizontal rules

private enum MDLayout {
    static let blockSpacing: CGFloat = 14
    static let listItemSpacing: CGFloat = 8
    static let proseLineSpacing: CGFloat = 6
}

struct MarkdownTextView: View {
    let text: String
    var isStreaming: Bool = false

    // Parse once per text change instead of on every body evaluation — re-parsing the
    // whole document (incl. tables) on every render was the main source of slowness.
    @State private var blocks: [MDBlock] = []
    @State private var parseTask: Task<Void, Never>?

    var body: some View {
        Group {
            if isStreaming {
                // Full markdown parse on every token was the main UI CPU cost. Plain text
                // while streaming; parse once when the reply finishes.
                streamingBody
            } else {
                renderedBody
            }
        }
        .font(.system(size: 15))
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { if !isStreaming, blocks.isEmpty { scheduleParse(text) } }
        .onChange(of: text) { _, newValue in
            guard !isStreaming else { return }
            scheduleParse(newValue)
        }
        .onChange(of: isStreaming) { _, streaming in
            if !streaming { scheduleParse(text) }
        }
    }

    private func scheduleParse(_ source: String) {
        parseTask?.cancel()
        let captured = source
        parseTask = Task { @MainActor in
            let parsed = await Task.detached(priority: .utility) {
                mdParseBlocks(captured)
            }.value
            guard !Task.isCancelled else { return }
            blocks = parsed
        }
    }

    private var streamingBody: some View {
        VStack(alignment: .leading, spacing: MDLayout.blockSpacing) {
            StreamingPlainTextView(
                text: text,
                fontSize: 15,
                lineSpacing: MDLayout.proseLineSpacing
            )
            Rectangle()
                .fill(Color.primary)
                .frame(width: 2, height: 16)
                .opacity(0.8)
        }
    }

    private var renderedBody: some View {
        VStack(alignment: .leading, spacing: MDLayout.blockSpacing) {
            MDBlocksView(blocks: blocks)
        }
    }
}

// MARK: - Block list renderer (shared by top-level and blockquotes)

struct MDBlocksView: View {
    fileprivate let blocks: [MDBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: MDLayout.blockSpacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(for block: MDBlock) -> some View {
        switch block {
        case .paragraph(let spans):
            Text(mdAttributed(spans))
                .lineSpacing(MDLayout.proseLineSpacing)
                .fixedSize(horizontal: false, vertical: true)

        case .heading(let level, let spans):
            Text(mdAttributed(spans))
                .font(headingFont(level))
                .fontWeight(level == 1 ? .bold : .semibold)
                .lineSpacing(MDLayout.proseLineSpacing - 1)
                .padding(.top, level <= 2 ? 6 : 2)
                .fixedSize(horizontal: false, vertical: true)

        case .codeBlock(let lang, let code):
            CodeBlockView(language: lang, code: code)

        case .horizontalRule:
            Divider()

        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)

        case .blockquote(let inner):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Theme.accent.opacity(0.5))
                    .frame(width: 3)
                MDBlocksView(blocks: inner)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)

        case .list(let items):
            MDListView(items: items)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title
        case 2: return .title2
        case 3: return .title3
        default: return .headline
        }
    }
}

// MARK: - List renderer

struct MDListView: View {
    fileprivate let items: [MDListItem]

    var body: some View {
        VStack(alignment: .leading, spacing: MDLayout.listItemSpacing) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 8) {
                    if item.level > 0 {
                        Color.clear.frame(width: CGFloat(item.level) * 16, height: 1)
                    }
                    marker(for: item)
                        .padding(.top, 2)
                    Text(mdAttributed(item.spans))
                        .lineSpacing(MDLayout.proseLineSpacing)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    @ViewBuilder
    private func marker(for item: MDListItem) -> some View {
        switch item.marker {
        case .bullet:
            Text("•")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.secondary)
                .frame(minWidth: 12, alignment: .trailing)
        case .ordered(let n):
            Text("\(n).")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(minWidth: 18, alignment: .trailing)
        case .task(let done):
            Image(systemName: done ? "checkmark.square.fill" : "square")
                .font(.system(size: 13))
                .foregroundStyle(done ? Theme.accent : Color.secondary)
                .frame(minWidth: 16)
        }
    }
}

// MARK: - Code Block View (with lightweight syntax highlighting)

struct CodeBlockView: View {
    let language: String
    let code: String
    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(language.isEmpty ? "code" : language.lowercased())
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: copyCode) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12))
                        .foregroundStyle(copied ? Theme.success : Color.secondary)
                        .frame(width: 22, height: 20)
                        .background(hovering ? Theme.hoverFill : .clear,
                                    in: RoundedRectangle(cornerRadius: 5))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering = $0 }
                .help(copied ? "已复制" : "复制")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(mdHighlight(code, language: language))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Theme.codeText)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
        .background(Theme.codeSurface)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func copyCode() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        withAnimation { copied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation { copied = false }
        }
    }
}

// MARK: - Markdown Table View (Codex-style)
// Borderless table: horizontal hairlines only, generous row padding, no vertical rules.
// Short first-column labels (e.g. 国家名) stack vertically like Codex.

struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    private var columnCount: Int {
        max(headers.count, rows.map(\.count).max() ?? 0)
    }

    var body: some View {
        VStack(spacing: 0) {
            row(headers, isHeader: true)
            tableRule(emphasized: true)
            ForEach(rows.indices, id: \.self) { r in
                row(rows[r], isHeader: false)
                if r < rows.count - 1 {
                    tableRule(emphasized: false)
                }
            }
        }
    }

    private func tableRule(emphasized: Bool) -> some View {
        Rectangle()
            .fill(emphasized ? Theme.tableRuleStrong : Theme.tableRule)
            .frame(height: Theme.panelDividerThickness)
    }

    private func row(_ cells: [String], isHeader: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(0..<columnCount, id: \.self) { c in
                cellView(cells[safe: c] ?? "", column: c, isHeader: isHeader)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func cellView(_ raw: String, column: Int, isHeader: Bool) -> some View {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if column == 0 && !isHeader && shouldStackVertically(text) {
            VStack(spacing: 1) {
                ForEach(Array(text.enumerated()), id: \.offset) { _, ch in
                    Text(String(ch))
                        .font(.system(size: 14))
                        .foregroundStyle(.primary)
                }
            }
            .frame(width: Theme.tableFirstColumnWidth, alignment: .center)
            .padding(.vertical, Theme.tableCellPaddingV)
        } else {
            Text(mdAttributed(mdParseInline(raw)))
                .font(.system(size: 14, weight: isHeader ? .semibold : .regular))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .frame(
                    maxWidth: column == 0 ? Theme.tableFirstColumnWidth : .infinity,
                    alignment: .topLeading
                )
                .padding(.vertical, Theme.tableCellPaddingV)
        }
    }

    /// Stack 2–4 character labels vertically in the first column (e.g. 美国 → 美/国).
    private func shouldStackVertically(_ text: String) -> Bool {
        guard text.count >= 2, text.count <= 4 else { return false }
        guard !text.contains(where: \.isWhitespace) else { return false }
        return true
    }
}

// MARK: - Inline rendering (AttributedString)

/// Render inline spans to an AttributedString (handles links, which become tappable).
fileprivate func mdAttributed(_ spans: [MDSpan]) -> AttributedString {
    var out = AttributedString("")
    for span in spans {
        switch span {
        case .plain(let s):
            out += AttributedString(s)
        case .bold(let s):
            var a = AttributedString(s); a.inlinePresentationIntent = .stronglyEmphasized; out += a
        case .italic(let s):
            var a = AttributedString(s); a.inlinePresentationIntent = .emphasized; out += a
        case .boldItalic(let s):
            var a = AttributedString(s)
            a.inlinePresentationIntent = [.stronglyEmphasized, .emphasized]; out += a
        case .inlineCode(let s):
            // Pad with hair spaces so the background highlight reads as a pill rather than
            // hugging the glyphs. AttributedString backgrounds can't carry real padding.
            var a = AttributedString("\u{2009}\(s)\u{2009}")
            a.font = .system(size: 13.5, design: .monospaced)
            a.foregroundColor = .primary
            a.backgroundColor = Color.primary.opacity(0.06)
            out += a
        case .link(let text, let url):
            var a = AttributedString(text)
            if let u = URL(string: url) { a.link = u }
            a.foregroundColor = Theme.accent
            a.underlineStyle = .single
            out += a
        }
    }
    return out
}

// MARK: - Inline parser

/// Remove emoji from inline text. The model is told not to use emoji, but doesn't
/// always comply, so we strip them at render time. Code blocks bypass this (they
/// don't go through the inline parser), and plain digits / # / * are preserved.
fileprivate func mdStripEmoji(_ s: String) -> String {
    var result = ""
    for ch in s {
        let isEmoji = ch.unicodeScalars.contains { sc in
            sc.properties.isEmojiPresentation
                || sc.properties.isEmojiModifier
                || sc.properties.isEmojiModifierBase
                || sc.value == 0x200D                       // zero-width joiner
                || (0xFE00...0xFE0F).contains(sc.value)     // variation selectors
                || (0x1F000...0x1FAFF).contains(sc.value)   // pictographs / symbols
                || (0x2600...0x27BF).contains(sc.value)     // misc symbols + dingbats
                || (0x1F1E6...0x1F1FF).contains(sc.value)   // regional indicators
        }
        if !isEmoji { result.append(ch) }
    }
    // Collapse double spaces left behind by removed emoji.
    while result.contains("  ") {
        result = result.replacingOccurrences(of: "  ", with: " ")
    }
    return result
}

fileprivate func mdParseInline(_ rawInput: String) -> [MDSpan] {
    let raw = mdStripEmoji(rawInput)
    var spans: [MDSpan] = []
    var buffer = ""
    var idx = raw.startIndex

    func flush() {
        if !buffer.isEmpty { spans.append(.plain(buffer)); buffer = "" }
    }

    while idx < raw.endIndex {
        let ch = raw[idx]

        // Link [text](url)
        if ch == "[", let closeBracket = raw[idx...].firstIndex(of: "]") {
            let afterBracket = raw.index(after: closeBracket)
            if afterBracket < raw.endIndex, raw[afterBracket] == "(",
               let closeParen = raw[afterBracket...].firstIndex(of: ")") {
                let textStart = raw.index(after: idx)
                let urlStart = raw.index(after: afterBracket)
                let linkText = String(raw[textStart..<closeBracket])
                let linkURL = String(raw[urlStart..<closeParen])
                flush()
                spans.append(.link(text: linkText, url: linkURL))
                idx = raw.index(after: closeParen)
                continue
            }
        }

        // Inline code `code`
        if ch == "`" {
            let next = raw.index(after: idx)
            if let end = raw[next...].firstIndex(of: "`") {
                flush()
                spans.append(.inlineCode(String(raw[next..<end])))
                idx = raw.index(after: end)
                continue
            }
        }

        // Bold-italic ***
        if raw[idx...].hasPrefix("***") {
            let searchFrom = raw.index(idx, offsetBy: 3, limitedBy: raw.endIndex) ?? raw.endIndex
            if let end = raw[searchFrom...].range(of: "***") {
                flush()
                spans.append(.boldItalic(String(raw[searchFrom..<end.lowerBound])))
                idx = end.upperBound
                continue
            }
        }

        // Bold **
        if raw[idx...].hasPrefix("**") {
            let searchFrom = raw.index(idx, offsetBy: 2, limitedBy: raw.endIndex) ?? raw.endIndex
            if let end = raw[searchFrom...].range(of: "**") {
                flush()
                spans.append(.bold(String(raw[searchFrom..<end.lowerBound])))
                idx = end.upperBound
                continue
            }
        }

        // Italic *
        if ch == "*" {
            let next = raw.index(after: idx)
            if let end = raw[next...].firstIndex(of: "*") {
                flush()
                spans.append(.italic(String(raw[next..<end])))
                idx = raw.index(after: end)
                continue
            }
        }

        buffer.append(ch)
        idx = raw.index(after: idx)
    }

    flush()
    return spans
}

// MARK: - Block parser

fileprivate func mdParseBlocks(_ raw: String) -> [MDBlock] {
    var blocks: [MDBlock] = []
    let lines = raw.components(separatedBy: "\n")
    var i = 0

    while i < lines.count {
        let line = lines[i]
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        // Blank line
        if trimmed.isEmpty { i += 1; continue }

        // Fenced code block
        if trimmed.hasPrefix("```") {
            let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            var code = ""
            i += 1
            while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                code += (code.isEmpty ? "" : "\n") + lines[i]
                i += 1
            }
            blocks.append(.codeBlock(language: lang, code: code))
            i += 1
            continue
        }

        // Horizontal rule
        if trimmed == "---" || trimmed == "***" || trimmed == "___" {
            blocks.append(.horizontalRule)
            i += 1
            continue
        }

        // Heading
        if line.hasPrefix("#") {
            var level = 0
            var rest = line
            while rest.hasPrefix("#") { level += 1; rest = String(rest.dropFirst()) }
            let spans = mdParseInline(rest.trimmingCharacters(in: .whitespaces))
            blocks.append(.heading(level: min(level, 6), spans: spans))
            i += 1
            continue
        }

        // Blockquote
        if trimmed.hasPrefix(">") {
            var quoted: [String] = []
            while i < lines.count {
                let t = lines[i].trimmingCharacters(in: .whitespaces)
                guard t.hasPrefix(">") else { break }
                var inner = String(t.dropFirst())
                if inner.hasPrefix(" ") { inner.removeFirst() }
                quoted.append(inner)
                i += 1
            }
            blocks.append(.blockquote(mdParseBlocks(quoted.joined(separator: "\n"))))
            continue
        }

        // List (unordered / ordered / task)
        if mdListMarker(line) != nil {
            var items: [MDListItem] = []
            while i < lines.count {
                guard let item = mdListItem(lines[i]) else { break }
                items.append(item)
                i += 1
            }
            blocks.append(.list(items))
            continue
        }

        // Table
        if line.contains("|"), i + 1 < lines.count, mdIsTableSeparator(lines[i + 1]) {
            let headers = mdParseTableRow(line)
            i += 2
            var rows: [[String]] = []
            while i < lines.count {
                let r = lines[i]
                if r.trimmingCharacters(in: .whitespaces).isEmpty || !r.contains("|") { break }
                rows.append(mdParseTableRow(r))
                i += 1
            }
            blocks.append(.table(headers: headers, rows: rows))
            continue
        }

        // Paragraph — collect consecutive lines until a block boundary.
        var para = ""
        while i < lines.count {
            let l = lines[i]
            let lt = l.trimmingCharacters(in: .whitespaces)
            if lt.isEmpty || lt.hasPrefix("```") || l.hasPrefix("#") || lt.hasPrefix(">") {
                break
            }
            if mdListMarker(l) != nil { break }
            if l.contains("|"), i + 1 < lines.count, mdIsTableSeparator(lines[i + 1]) { break }
            para += (para.isEmpty ? "" : " ") + l
            i += 1
        }
        if !para.isEmpty {
            blocks.append(.paragraph(spans: mdParseInline(para)))
        }
    }

    return blocks
}

// MARK: - List helpers

/// Returns the marker kind for a list line, or nil if it isn't a list item.
fileprivate func mdListMarker(_ line: String) -> MDListMarker? {
    let indent = line.prefix { $0 == " " }.count
    let body = line.dropFirst(indent)

    // Unordered: -, *, +
    if let first = body.first, first == "-" || first == "*" || first == "+" {
        let after = body.dropFirst()
        guard after.first == " " else { return nil }
        let content = after.drop { $0 == " " }
        // Task list: [ ] or [x]
        if content.hasPrefix("[ ]") || content.hasPrefix("[]") {
            return .task(false)
        }
        if content.hasPrefix("[x]") || content.hasPrefix("[X]") {
            return .task(true)
        }
        return .bullet
    }

    // Ordered: 1. or 1)
    let digits = body.prefix { $0.isNumber }
    if !digits.isEmpty {
        let rest = body.dropFirst(digits.count)
        if let sep = rest.first, sep == "." || sep == ")", rest.dropFirst().first == " " {
            return .ordered(Int(digits) ?? 1)
        }
    }
    return nil
}

fileprivate func mdListItem(_ line: String) -> MDListItem? {
    guard let marker = mdListMarker(line) else { return nil }
    let indent = line.prefix { $0 == " " }.count
    let level = min(indent / 2, 6)
    var body = String(line.dropFirst(indent))

    // Drop the marker token.
    switch marker {
    case .bullet, .task:
        body = String(body.dropFirst())              // the -, *, +
        body = String(body.drop { $0 == " " })
        // Strip the checkbox token for tasks.
        if case .task = marker {
            if body.hasPrefix("[ ]") { body.removeFirst(3) }
            else if body.hasPrefix("[]") { body.removeFirst(2) }
            else if body.hasPrefix("[x]") || body.hasPrefix("[X]") { body.removeFirst(3) }
            body = String(body.drop { $0 == " " })
        }
    case .ordered:
        body = String(body.drop { $0.isNumber })     // digits
        if let f = body.first, f == "." || f == ")" { body.removeFirst() }
        body = String(body.drop { $0 == " " })
    }

    return MDListItem(level: level, marker: marker, spans: mdParseInline(body))
}

// MARK: - Table helpers

fileprivate func mdIsTableSeparator(_ line: String) -> Bool {
    let t = line.trimmingCharacters(in: .whitespaces)
    guard t.contains("-"), t.contains("|") else { return false }
    let cells = t.split(separator: "|", omittingEmptySubsequences: true)
    guard !cells.isEmpty else { return false }
    return cells.allSatisfy { cell in
        let c = cell.trimmingCharacters(in: .whitespaces)
        return !c.isEmpty && c.allSatisfy { $0 == "-" || $0 == ":" }
    }
}

fileprivate func mdParseTableRow(_ line: String) -> [String] {
    var s = line.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("|") { s.removeFirst() }
    if s.hasSuffix("|") { s.removeLast() }
    return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
}

// MARK: - Syntax highlighting

private enum HL {
    // Appearance-adaptive: darker, saturated tones on the light surface;
    // brighter tones on the dark surface.
    static let keyword = Theme.dynamic(light: NSColor(red: 0.36, green: 0.45, blue: 0.96, alpha: 1),
                                       dark:  NSColor(red: 0.55, green: 0.62, blue: 1.00, alpha: 1))
    static let string  = Theme.dynamic(light: NSColor(red: 0.80, green: 0.36, blue: 0.34, alpha: 1),
                                       dark:  NSColor(red: 0.93, green: 0.58, blue: 0.55, alpha: 1))
    static let number  = Theme.dynamic(light: NSColor(red: 0.55, green: 0.42, blue: 0.86, alpha: 1),
                                       dark:  NSColor(red: 0.74, green: 0.62, blue: 0.98, alpha: 1))
    static let comment = Theme.dynamic(light: NSColor(white: 0.55, alpha: 1),
                                       dark:  NSColor(white: 0.58, alpha: 1))
    static let keywords: Set<String> = [
        "let", "var", "func", "function", "def", "class", "struct", "enum", "protocol",
        "extension", "interface", "return", "if", "else", "elif", "for", "while", "switch",
        "case", "default", "break", "continue", "import", "from", "export", "public",
        "private", "internal", "fileprivate", "static", "final", "const", "new", "try",
        "catch", "finally", "throw", "throws", "async", "await", "guard", "in", "is", "as",
        "true", "false", "nil", "null", "None", "True", "False", "self", "this", "super",
        "void", "int", "string", "bool", "double", "float", "type", "where", "do", "end",
        "lambda", "yield", "with", "and", "or", "not", "print", "echo"
    ]
    /// Languages where `#` starts a line comment.
    static let hashComment: Set<String> = [
        "sh", "bash", "zsh", "shell", "console", "python", "py", "ruby", "rb",
        "yaml", "yml", "toml", "makefile", "make", "perl", "r"
    ]
}

/// Very small, language-agnostic highlighter. Colors strings, numbers, comments,
/// and a generic keyword set. Falls back to plain text for very large blocks.
fileprivate func mdHighlight(_ code: String, language: String) -> AttributedString {
    guard code.count < 8000 else { return AttributedString(code) }

    let lang = language.lowercased()
    let hashIsComment = HL.hashComment.contains(lang)
    let chars = Array(code)
    var out = AttributedString("")
    var i = 0

    func emit(_ s: String, _ color: Color?) {
        var a = AttributedString(s)
        if let color { a.foregroundColor = color }
        out += a
    }

    func isIdent(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }

    while i < chars.count {
        let c = chars[i]

        // Line comment: // or # (shell/python)
        if (c == "/" && i + 1 < chars.count && chars[i + 1] == "/") || (c == "#" && hashIsComment) {
            var j = i
            while j < chars.count && chars[j] != "\n" { j += 1 }
            emit(String(chars[i..<j]), HL.comment)
            i = j
            continue
        }

        // Block comment /* ... */
        if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
            var j = i + 2
            while j + 1 < chars.count && !(chars[j] == "*" && chars[j + 1] == "/") { j += 1 }
            j = min(j + 2, chars.count)
            emit(String(chars[i..<j]), HL.comment)
            i = j
            continue
        }

        // String literal: " ' `
        if c == "\"" || c == "'" || c == "`" {
            let quote = c
            var j = i + 1
            while j < chars.count {
                if chars[j] == "\\" { j += 2; continue }
                if chars[j] == quote { j += 1; break }
                if chars[j] == "\n" { break }
                j += 1
            }
            j = min(j, chars.count)
            emit(String(chars[i..<j]), HL.string)
            i = j
            continue
        }

        // Number
        if c.isNumber {
            var j = i
            while j < chars.count && (chars[j].isNumber || chars[j] == "." || chars[j] == "_") { j += 1 }
            emit(String(chars[i..<j]), HL.number)
            i = j
            continue
        }

        // Identifier / keyword
        if c.isLetter || c == "_" {
            var j = i
            while j < chars.count && isIdent(chars[j]) { j += 1 }
            let word = String(chars[i..<j])
            emit(word, HL.keywords.contains(word) ? HL.keyword : nil)
            i = j
            continue
        }

        emit(String(c), nil)
        i += 1
    }

    return out
}

// MARK: - Small utilities

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

// MARK: - Data Model

private enum MDBlock {
    case paragraph(spans: [MDSpan])
    case heading(level: Int, spans: [MDSpan])
    case codeBlock(language: String, code: String)
    case horizontalRule
    case table(headers: [String], rows: [[String]])
    case blockquote([MDBlock])
    case list([MDListItem])
}

private enum MDSpan {
    case plain(String)
    case bold(String)
    case italic(String)
    case boldItalic(String)
    case inlineCode(String)
    case link(text: String, url: String)
}

fileprivate enum MDListMarker {
    case bullet
    case ordered(Int)
    case task(Bool)
}

fileprivate struct MDListItem {
    var level: Int
    var marker: MDListMarker
    var spans: [MDSpan]
}
