import Foundation

/// 一个刻意保持小巧的 Markdown → HTML 渲染器。
/// 支持标题、段落、列表、引用、代码块、表格、分割线和常见行内语法。
enum MarkdownRenderer {

    static func html(from markdown: String, title: String) -> String {
        let body = renderBlocks(markdown)
        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(escape(title))</title>
        <style>\(css)</style>
        </head>
        <body>
        \(body)
        </body>
        </html>
        """
    }

    // MARK: - Blocks

    private static func renderBlocks(_ source: String) -> String {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var output: [String] = []
        var paragraph: [String] = []
        var index = 0

        func flushParagraph() {
            guard !paragraph.isEmpty else { return }
            let text = paragraph.joined(separator: " ")
            output.append("<p>\(inline(text))</p>")
            paragraph.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            // 围栏代码块
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                let fence = String(trimmed.prefix(3))
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                while index < lines.count {
                    let current = lines[index]
                    if current.trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                        index += 1
                        break
                    }
                    code.append(current)
                    index += 1
                }
                let classAttribute = language.isEmpty ? "" : " class=\"language-\(escape(language))\""
                output.append("<pre><code\(classAttribute)>\(escape(code.joined(separator: "\n")))</code></pre>")
                continue
            }

            // 标题
            if let heading = firstMatch("^(#{1,6})\\s+(.*)$", in: trimmed) {
                flushParagraph()
                let level = heading[1].count
                output.append("<h\(level)>\(inline(heading[2]))</h\(level)>")
                index += 1
                continue
            }

            // 分割线
            if isHorizontalRule(trimmed) {
                flushParagraph()
                output.append("<hr>")
                index += 1
                continue
            }

            // 引用
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quote: [String] = []
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    guard current.hasPrefix(">") else { break }
                    quote.append(String(current.dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                output.append("<blockquote>\(renderBlocks(quote.joined(separator: "\n")))</blockquote>")
                continue
            }

            // 列表
            if let marker = listMarker(trimmed) {
                flushParagraph()
                var items: [String] = []
                let ordered = marker.ordered
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    if current.isEmpty { break }
                    if let next = listMarker(current), next.ordered == ordered {
                        items.append(next.text)
                        index += 1
                    } else if current.hasPrefix("  "), !items.isEmpty {
                        items[items.count - 1] += " " + current
                        index += 1
                    } else {
                        break
                    }
                }
                let tag = ordered ? "ol" : "ul"
                let rendered = items.map { "<li>\(inline($0))</li>" }.joined()
                output.append("<\(tag)>\(rendered)</\(tag)>")
                continue
            }

            // 表格
            if index + 1 < lines.count,
               trimmed.contains("|"),
               isTableSeparator(lines[index + 1]) {
                flushParagraph()
                let header = splitRow(trimmed)
                index += 2
                var rows: [[String]] = []
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    guard !current.isEmpty, current.contains("|") else { break }
                    rows.append(splitRow(current))
                    index += 1
                }
                var table = "<table><thead><tr>"
                table += header.map { "<th>\(inline($0))</th>" }.joined()
                table += "</tr></thead><tbody>"
                for row in rows {
                    table += "<tr>" + row.map { "<td>\(inline($0))</td>" }.joined() + "</tr>"
                }
                table += "</tbody></table>"
                output.append(table)
                continue
            }

            paragraph.append(trimmed)
            index += 1
        }

        flushParagraph()
        return output.joined(separator: "\n")
    }

    // MARK: - Inline

    private static func inline(_ text: String) -> String {
        var result = escape(text)

        // 先保护行内代码，避免其中的字符被后续规则误处理。
        var codeSpans: [String] = []
        result = replaceAll("`([^`]+)`", in: result) { groups in
            codeSpans.append("<code>\(groups[1])</code>")
            return "\u{0}\(codeSpans.count - 1)\u{0}"
        }

        // 图片要在链接前面处理。
        result = replaceAll("!\\[([^\\]]*)\\]\\(([^)\\s]+)(?:\\s+\"([^\"]*)\")?\\)", in: result) { groups in
            let url = sanitizeURL(groups[2])
            return "<img src=\"\(url)\" alt=\"\(groups[1])\">"
        }

        result = replaceAll("\\[([^\\]]+)\\]\\(([^)\\s]+)(?:\\s+\"([^\"]*)\")?\\)", in: result) { groups in
            let url = sanitizeURL(groups[2])
            return "<a href=\"\(url)\">\(groups[1])</a>"
        }

        result = replaceAll("\\*\\*([^*]+)\\*\\*", in: result) { "<strong>\($0[1])</strong>" }
        result = replaceAll("__([^_]+)__", in: result) { "<strong>\($0[1])</strong>" }
        result = replaceAll("\\*([^*]+)\\*", in: result) { "<em>\($0[1])</em>" }
        result = replaceAll("_([^_]+)_", in: result) { "<em>\($0[1])</em>" }
        result = replaceAll("~~([^~]+)~~", in: result) { "<del>\($0[1])</del>" }

        for (offset, code) in codeSpans.enumerated() {
            result = result.replacingOccurrences(of: "\u{0}\(offset)\u{0}", with: code)
        }
        return result
    }

    // MARK: - Helpers

    private static func isHorizontalRule(_ line: String) -> Bool {
        let stripped = line.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy { $0 == "-" }
            || stripped.allSatisfy { $0 == "*" }
            || stripped.allSatisfy { $0 == "_" }
    }

    private static func listMarker(_ line: String) -> (ordered: Bool, text: String)? {
        if let match = firstMatch("^[-*+]\\s+(.*)$", in: line) {
            return (false, match[1])
        }
        if let match = firstMatch("^\\d+[.)]\\s+(.*)$", in: line) {
            return (true, match[1])
        }
        return nil
    }

    private static func splitRow(_ line: String) -> [String] {
        var value = line.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("|") { value.removeFirst() }
        if value.hasSuffix("|") { value.removeLast() }
        return value
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let cells = splitRow(line)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let core = cell
                .replacingOccurrences(of: ":", with: "")
                .trimmingCharacters(in: .whitespaces)
            return core.count >= 3 && core.allSatisfy { $0 == "-" }
        }
    }

    private static func sanitizeURL(_ raw: String) -> String {
        let lower = raw.lowercased()
        if lower.hasPrefix("javascript:") || lower.hasPrefix("data:") || lower.hasPrefix("vbscript:") {
            return "#"
        }
        return raw
    }

    private static func firstMatch(_ pattern: String, in string: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(string.startIndex..<string.endIndex, in: string)
        guard let match = regex.firstMatch(in: string, range: range) else { return nil }
        var groups: [String] = []
        for index in 0..<match.numberOfRanges {
            let groupRange = match.range(at: index)
            if groupRange.location == NSNotFound {
                groups.append("")
            } else if let swiftRange = Range(groupRange, in: string) {
                groups.append(String(string[swiftRange]))
            } else {
                groups.append("")
            }
        }
        return groups
    }

    private static func replaceAll(
        _ pattern: String,
        in source: String,
        transform: ([String]) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let ns = source as NSString
        let matches = regex.matches(in: source, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return source }

        var result = source
        for match in matches.reversed() {
            var groups: [String] = []
            for index in 0..<match.numberOfRanges {
                let groupRange = match.range(at: index)
                groups.append(groupRange.location == NSNotFound ? "" : ns.substring(with: groupRange))
            }
            guard let swiftRange = Range(match.range, in: result) else { continue }
            result.replaceSubrange(swiftRange, with: transform(groups))
        }
        return result
    }

    private static func escape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    // MARK: - Style

    private static let css = """
    :root { color-scheme: light dark; }
    * { box-sizing: border-box; }
    html, body { margin: 0; padding: 0; }
    body {
        max-width: 860px;
        margin: 0 auto;
        padding: 30px 36px 56px;
        font: 15px/1.68 -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", sans-serif;
        color: #1d1d1f;
        background: transparent;
        word-wrap: break-word;
        -webkit-font-smoothing: antialiased;
    }
    h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin: 1.6em 0 0.6em; font-weight: 650; }
    h1 { font-size: 2em; margin-top: 0.4em; }
    h2 { font-size: 1.55em; padding-bottom: 0.28em; border-bottom: 1px solid rgba(128,128,128,0.22); }
    h3 { font-size: 1.25em; }
    p { margin: 0.85em 0; }
    a { color: #0066cc; text-decoration: none; }
    a:hover { text-decoration: underline; }
    code, pre, kbd, samp {
        font-family: ui-monospace, "SF Mono", SFMono-Regular, Menlo, Consolas, monospace;
    }
    code {
        font-size: 0.9em;
        padding: 0.15em 0.4em;
        border-radius: 5px;
        background: rgba(128,128,128,0.13);
    }
    pre {
        padding: 16px 18px;
        border-radius: 9px;
        background: rgba(128,128,128,0.11);
        overflow-x: auto;
        line-height: 1.5;
    }
    pre code { padding: 0; background: transparent; font-size: 0.88em; }
    blockquote {
        margin: 1em 0;
        padding: 0.2em 1em;
        border-left: 3px solid rgba(128,128,128,0.45);
        color: #555;
    }
    blockquote p { margin: 0.5em 0; }
    ul, ol { padding-left: 1.6em; margin: 0.7em 0; }
    li { margin: 0.28em 0; }
    hr { border: 0; border-top: 1px solid rgba(128,128,128,0.28); margin: 2em 0; }
    img { max-width: 100%; height: auto; border-radius: 6px; }
    table { border-collapse: collapse; margin: 1em 0; width: 100%; font-size: 0.95em; }
    th, td { border: 1px solid rgba(128,128,128,0.28); padding: 7px 10px; text-align: left; vertical-align: top; }
    th { background: rgba(128,128,128,0.10); font-weight: 600; }
    @media (prefers-color-scheme: dark) {
        body { color: #e8e8ed; }
        h2 { border-bottom-color: rgba(255,255,255,0.16); }
        a { color: #5eaaff; }
        code, pre, th { background: rgba(255,255,255,0.09); }
        blockquote { color: #a8a8ae; border-left-color: rgba(255,255,255,0.3); }
        hr { border-top-color: rgba(255,255,255,0.18); }
        th, td { border-color: rgba(255,255,255,0.18); }
    }
    """
}
