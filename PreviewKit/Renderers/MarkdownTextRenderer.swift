import AppKit

/// 原生 Markdown 渲染器：直接生成 NSAttributedString。
/// Quick Look 扩展里 WebKit 的 WebContent 进程起不来，所有格式都用 AppKit 画。
enum MarkdownTextRenderer {

    private static let bodySize: CGFloat = 13.5
    private static let codeSize: CGFloat = 12

    static func render(_ markdown: String, baseURL: URL? = nil) -> NSAttributedString {
        let output = NSMutableAttributedString()
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            // 围栏代码块
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fence = String(trimmed.prefix(3))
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
                appendCodeBlock(code.joined(separator: "\n"), to: output)
                continue
            }

            // 标题
            if let heading = headingLevel(trimmed) {
                let text = String(trimmed.dropFirst(heading.level + 1))
                appendHeading(text, level: heading.level, to: output, baseURL: baseURL)
                index += 1
                continue
            }

            // 分割线
            if isHorizontalRule(trimmed) {
                appendRule(to: output)
                index += 1
                continue
            }

            // 引用
            if trimmed.hasPrefix(">") {
                var quote: [String] = []
                while index < lines.count {
                    let current = lines[index].trimmingCharacters(in: .whitespaces)
                    guard current.hasPrefix(">") else { break }
                    var body = String(current.dropFirst())
                    if body.hasPrefix(" ") { body.removeFirst() }
                    quote.append(body)
                    index += 1
                }
                appendQuote(quote.joined(separator: "\n"), to: output, baseURL: baseURL)
                continue
            }

            // 表格
            if isTableStart(lines, at: index) {
                var header: [String] = []
                var rows: [[String]] = []
                header = tableCells(line)
                index += 2
                while index < lines.count, lines[index].contains("|") {
                    rows.append(tableCells(lines[index]))
                    index += 1
                }
                appendTable(header: header, rows: rows, to: output)
                continue
            }

            // 列表
            if listMarker(line) != nil {
                index = appendList(lines, from: index, to: output, baseURL: baseURL)
                continue
            }

            // 普通段落
            var paragraph: [String] = []
            while index < lines.count {
                let current = lines[index]
                let currentTrimmed = current.trimmingCharacters(in: .whitespaces)
                if currentTrimmed.isEmpty { break }
                if currentTrimmed.hasPrefix("```") || currentTrimmed.hasPrefix("~~~") { break }
                if headingLevel(currentTrimmed) != nil { break }
                if isHorizontalRule(currentTrimmed) { break }
                if currentTrimmed.hasPrefix(">") { break }
                if listMarker(current) != nil { break }
                if isTableStart(lines, at: index) { break }
                paragraph.append(currentTrimmed)
                index += 1
            }
            let text = paragraph.joined(separator: " ")
            appendParagraph(text, to: output, baseURL: baseURL)
        }

        return output
    }

    // MARK: - Blocks

    private static func appendParagraph(_ text: String, to output: NSMutableAttributedString, baseURL: URL?) {
        let style = paragraphStyle(spacingBefore: 0, spacingAfter: 9)
        let attributed = inline(text, size: bodySize, bold: false, color: .labelColor, baseURL: baseURL)
        attributed.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: attributed.length))
        attributed.append(NSAttributedString(string: "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 4),
            .paragraphStyle: style
        ]))
        output.append(attributed)
    }

    private static func appendHeading(_ text: String, level: Int, to output: NSMutableAttributedString, baseURL: URL?) {
        let sizes: [CGFloat] = [26, 22, 18, 15.5, 14, 13]
        let size = sizes[min(max(level - 1, 0), sizes.count - 1)]
        let before: CGFloat = level == 1 ? 14 : 18
        let style = paragraphStyle(spacingBefore: before, spacingAfter: 8)
        let attributed = inline(text, size: size, bold: true, color: .labelColor, baseURL: baseURL)
        attributed.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: attributed.length))
        attributed.append(NSAttributedString(string: "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 4),
            .paragraphStyle: style
        ]))
        output.append(attributed)
    }

    private static func appendCodeBlock(_ code: String, to output: NSMutableAttributedString) {
        let style = paragraphStyle(spacingBefore: 6, spacingAfter: 12, lineSpacing: 2, indent: 12, rightIndent: 12)
        let font = NSFont.monospacedSystemFont(ofSize: codeSize, weight: .regular)
        let attributed = NSMutableAttributedString(
            string: code.isEmpty ? " " : code,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor,
                .backgroundColor: NSColor.quaternaryLabelColor,
                .paragraphStyle: style
            ]
        )
        attributed.append(NSAttributedString(string: "\n", attributes: [
            .font: font,
            .paragraphStyle: style
        ]))
        output.append(attributed)
    }

    private static func appendQuote(_ text: String, to output: NSMutableAttributedString, baseURL: URL?) {
        let style = paragraphStyle(spacingBefore: 2, spacingAfter: 10, lineSpacing: 2, indent: 18)
        let attributed = inline(text, size: bodySize, bold: false, color: .secondaryLabelColor, baseURL: baseURL)
        attributed.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: attributed.length))
        output.append(attributed)
        output.append(NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: 4), .paragraphStyle: style]))
    }

    private static func appendRule(to output: NSMutableAttributedString) {
        let style = paragraphStyle(spacingBefore: 8, spacingAfter: 12)
        let rule = NSMutableAttributedString(
            string: String(repeating: "─", count: 44),
            attributes: [
                .font: NSFont.systemFont(ofSize: bodySize),
                .foregroundColor: NSColor.tertiaryLabelColor,
                .paragraphStyle: style
            ]
        )
        output.append(rule)
        output.append(NSAttributedString(string: "\n", attributes: [
            .font: NSFont.systemFont(ofSize: 4),
            .paragraphStyle: style
        ]))
    }

    private static func appendTable(header: [String], rows: [[String]], to output: NSMutableAttributedString) {
        guard !header.isEmpty else { return }
        let columns = max(header.count, rows.map(\.count).max() ?? 0)
        var widths = Array(repeating: 0, count: columns)
        for (column, cell) in header.enumerated() {
            widths[column] = max(widths[column], displayWidth(cell))
        }
        for row in rows {
            for (column, cell) in row.enumerated() where column < columns {
                widths[column] = max(widths[column], displayWidth(cell))
            }
        }

        func padded(_ cells: [String]) -> String {
            (0..<columns).map { column in
                let cell = column < cells.count ? cells[column] : ""
                return cell + String(repeating: " ", count: max(0, widths[column] - displayWidth(cell)))
            }.joined(separator: "  ")
        }

        let font = NSFont.monospacedSystemFont(ofSize: codeSize, weight: .regular)
        let headerFont = NSFont.monospacedSystemFont(ofSize: codeSize, weight: .bold)
        let style = paragraphStyle(spacingBefore: 4, spacingAfter: 12, lineSpacing: 2)
        let result = NSMutableAttributedString()
        result.append(NSAttributedString(string: padded(header) + "\n", attributes: [
            .font: headerFont,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: style
        ]))
        result.append(NSAttributedString(string: widths.map { String(repeating: "─", count: $0) }.joined(separator: "  ") + "\n", attributes: [
            .font: font,
            .foregroundColor: NSColor.tertiaryLabelColor,
            .paragraphStyle: style
        ]))
        for row in rows {
            result.append(NSAttributedString(string: padded(row) + "\n", attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: style
            ]))
        }
        output.append(result)
    }

    private static func appendList(_ lines: [String], from start: Int, to output: NSMutableAttributedString, baseURL: URL?) -> Int {
        var index = start

        while index < lines.count {
            guard let marker = listMarker(lines[index]) else { break }
            let leading = leadingIndent(lines[index])
            var text = String(lines[index].dropFirst(marker.length))
            index += 1
            // 合并缩进的续行
            while index < lines.count {
                let next = lines[index]
                let trimmed = next.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { break }
                let nextLeading = leadingIndent(next)
                if nextLeading > leading, listMarker(next) == nil, headingLevel(trimmed) == nil,
                   !trimmed.hasPrefix("```"), !trimmed.hasPrefix(">") {
                    text += " " + trimmed
                    index += 1
                } else {
                    break
                }
            }

            let extra = CGFloat(min(leading / 2, 3)) * 16
            let indent = 22 + extra
            let style = NSMutableParagraphStyle()
            style.firstLineHeadIndent = 0
            style.headIndent = indent
            style.lineSpacing = 2.5
            style.paragraphSpacing = 4
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent)]

            var bullet = marker.ordered ? "\(marker.number)." : "•"
            if text.hasPrefix("[ ] ") {
                bullet = "☐"
                text = String(text.dropFirst(4))
            } else if text.lowercased().hasPrefix("[x] ") {
                bullet = "☑"
                text = String(text.dropFirst(4))
            }
            let attributed = NSMutableAttributedString(
                string: bullet + "\t",
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: bodySize - 1, weight: .regular),
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .paragraphStyle: style
                ]
            )
            attributed.append(inline(text, size: bodySize, bold: false, color: .labelColor, baseURL: baseURL))
            attributed.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: attributed.length))
            attributed.append(NSAttributedString(string: "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 4),
                .paragraphStyle: style
            ]))
            output.append(attributed)
        }
        return index
    }

    // MARK: - Inline

    private struct InlineStyle {
        var bold = false
        var italic = false
        var strike = false
        var code = false
    }

    private static func inline(_ text: String, size: CGFloat, bold: Bool, color: NSColor, baseURL: URL?) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        var style = InlineStyle()
        style.bold = bold
        parse(Array(text), index: 0, end: text.count, style: style, size: size, color: color, baseURL: baseURL, into: result)
        return result
    }

    private static func parse(
        _ chars: [Character],
        index: Int,
        end: Int,
        style: InlineStyle,
        size: CGFloat,
        color: NSColor,
        baseURL: URL?,
        into output: NSMutableAttributedString
    ) {
        var i = index
        func appendLiteral(_ text: String) {
            guard !text.isEmpty else { return }
            output.append(NSAttributedString(string: text, attributes: attributes(style, size: size, color: color)))
        }

        while i < end {
            let char = chars[i]

            // 转义
            if char == "\\", i + 1 < end {
                appendLiteral(String(chars[i + 1]))
                i += 2
                continue
            }

            // 行内代码
            if char == "`" {
                if let close = find(chars, from: i + 1, to: end, char: "`") {
                    let content = String(chars[(i + 1)..<close])
                    var codeStyle = style
                    codeStyle.code = true
                    output.append(NSAttributedString(
                        string: content.replacingOccurrences(of: " ", with: "\u{00A0}"),
                        attributes: attributes(codeStyle, size: size, color: color)
                    ))
                    i = close + 1
                    continue
                }
            }

            // 粗体
            if char == "*" || char == "_" {
                let marker = String(repeating: char, count: 2)
                if hasPrefix(chars, at: i, end: end, marker: marker),
                   let close = findMarker(chars, from: i + 2, to: end, marker: marker) {
                    var nested = style
                    nested.bold = true
                    parse(chars, index: i + 2, end: close, style: nested, size: size, color: color, baseURL: baseURL, into: output)
                    i = close + 2
                    continue
                }
                // 斜体
                if let close = findMarker(chars, from: i + 1, to: end, marker: String(char)) {
                    var nested = style
                    nested.italic = true
                    parse(chars, index: i + 1, end: close, style: nested, size: size, color: color, baseURL: baseURL, into: output)
                    i = close + 1
                    continue
                }
            }

            // 删除线
            if char == "~", hasPrefix(chars, at: i, end: end, marker: "~~"),
               let close = findMarker(chars, from: i + 2, to: end, marker: "~~") {
                var nested = style
                nested.strike = true
                parse(chars, index: i + 2, end: close, style: nested, size: size, color: color, baseURL: baseURL, into: output)
                i = close + 2
                continue
            }

            // 图片：显示 alt 文本
            if char == "!", i + 1 < end, chars[i + 1] == "[" {
                if let altClose = find(chars, from: i + 2, to: end, char: "]"), altClose + 1 < end, chars[altClose + 1] == "(",
                   let urlClose = find(chars, from: altClose + 2, to: end, char: ")") {
                    let alt = String(chars[(i + 2)..<altClose])
                    var imageStyle = style
                    imageStyle.italic = true
                    output.append(NSAttributedString(string: alt.isEmpty ? "图片" : alt, attributes: attributes(imageStyle, size: size, color: .secondaryLabelColor)))
                    _ = baseURL
                    i = urlClose + 1
                    continue
                }
            }

            // 链接
            if char == "[" {
                if let textClose = find(chars, from: i + 1, to: end, char: "]"), textClose + 1 < end, chars[textClose + 1] == "(",
                   let urlClose = find(chars, from: textClose + 2, to: end, char: ")") {
                    let label = String(chars[(i + 1)..<textClose])
                    let destination = String(chars[(textClose + 2)..<urlClose])
                    let link = NSMutableAttributedString()
                    parse(Array(label), index: 0, end: label.count, style: style, size: size, color: .linkColor, baseURL: baseURL, into: link)
                    if let url = resolve(destination, baseURL: baseURL) {
                        link.addAttribute(.link, value: url, range: NSRange(location: 0, length: link.length))
                        link.addAttribute(.foregroundColor, value: NSColor.linkColor, range: NSRange(location: 0, length: link.length))
                    }
                    output.append(link)
                    i = urlClose + 1
                    continue
                }
            }

            appendLiteral(String(char))
            i += 1
        }
    }

    private static func attributes(_ style: InlineStyle, size: CGFloat, color: NSColor) -> [NSAttributedString.Key: Any] {
        var result: [NSAttributedString.Key: Any] = [:]
        if style.code {
            let weight: NSFont.Weight = style.bold ? .bold : .regular
            result[.font] = NSFont.monospacedSystemFont(ofSize: max(size - 1.5, 9), weight: weight)
            result[.backgroundColor] = NSColor.quaternaryLabelColor
        } else {
            var font = NSFont.systemFont(ofSize: size, weight: style.bold ? .semibold : .regular)
            if style.italic {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            }
            result[.font] = font
        }
        result[.foregroundColor] = color
        if style.strike {
            result[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        return result
    }

    // MARK: - Helpers

    private static func paragraphStyle(
        spacingBefore: CGFloat,
        spacingAfter: CGFloat,
        lineSpacing: CGFloat = 2.5,
        indent: CGFloat = 0,
        rightIndent: CGFloat = 0
    ) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacingBefore = spacingBefore
        style.paragraphSpacing = spacingAfter
        style.lineSpacing = lineSpacing
        style.firstLineHeadIndent = indent
        style.headIndent = indent
        style.lineBreakMode = .byWordWrapping
        if indent > 0 {
            style.tabStops = [NSTextTab(textAlignment: .left, location: indent - 4)]
        }
        _ = rightIndent
        return style
    }

    private static func headingLevel(_ line: String) -> (level: Int, length: Int)? {
        guard line.hasPrefix("#") else { return nil }
        let hashes = line.prefix { $0 == "#" }.count
        guard hashes >= 1, hashes <= 6 else { return nil }
        let after = line.index(line.startIndex, offsetBy: hashes)
        guard after < line.endIndex, line[after] == " " else { return nil }
        return (hashes, hashes)
    }

    private static func isHorizontalRule(_ line: String) -> Bool {
        let compact = line.filter { $0 != " " && $0 != "\t" }
        guard compact.count >= 3 else { return false }
        return Set(compact) == ["-"] || Set(compact) == ["*"] || Set(compact) == ["_"]
    }

    private static func leadingIndent(_ line: String) -> Int {
        var count = 0
        for char in line {
            if char == " " {
                count += 1
            } else if char == "\t" {
                count += 4
            } else {
                break
            }
        }
        return count
    }

    private static func listMarker(_ line: String) -> (length: Int, ordered: Bool, number: Int)? {        let chars = Array(line)
        var i = 0
        while i < chars.count, chars[i] == " " || chars[i] == "\t" { i += 1 }
        guard i < chars.count else { return nil }

        if chars[i] == "-" || chars[i] == "*" || chars[i] == "+" {
            guard i + 1 < chars.count, chars[i + 1] == " " else { return nil }
            return (i + 2, false, 0)
        }

        var digits = 0
        var number = 0
        while i < chars.count, chars[i].isNumber {
            number = number * 10 + (Int(String(chars[i])) ?? 0)
            digits += 1
            i += 1
        }
        guard digits > 0, i + 1 < chars.count, chars[i] == ".", chars[i + 1] == " " else { return nil }
        return (i + 2, true, number)
    }

    private static func isTableStart(_ lines: [String], at index: Int) -> Bool {
        guard index + 1 < lines.count, lines[index].contains("|") else { return false }
        let separator = tableCells(lines[index + 1])
        guard !separator.isEmpty else { return false }
        return separator.allSatisfy { cell in
            let trimmed = cell.trimmingCharacters(in: .whitespaces)
            guard trimmed.count >= 3 else { return false }
            let core = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return core.count >= 3 && core.allSatisfy { $0 == "-" }
        }
    }

    private static func tableCells(_ line: String) -> [String] {
        var text = line.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("|") { text.removeFirst() }
        if text.hasSuffix("|") { text.removeLast() }
        return text.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func displayWidth(_ text: String) -> Int {
        text.reduce(0) { total, char in
            let scalar = char.unicodeScalars.first?.value ?? 0
            return total + ((scalar >= 0x1100 && scalar <= 0xFFFF) ? 2 : 1)
        }
    }

    private static func find(_ chars: [Character], from start: Int, to end: Int, char: Character) -> Int? {
        var i = start
        while i < end {
            if chars[i] == "\\" { i += 2; continue }
            if chars[i] == char { return i }
            i += 1
        }
        return nil
    }

    private static func hasPrefix(_ chars: [Character], at index: Int, end: Int, marker: String) -> Bool {
        let markerChars = Array(marker)
        guard index + markerChars.count <= end else { return false }
        for offset in 0..<markerChars.count where chars[index + offset] != markerChars[offset] {
            return false
        }
        return true
    }

    private static func findMarker(_ chars: [Character], from start: Int, to end: Int, marker: String) -> Int? {
        let markerChars = Array(marker)
        guard !markerChars.isEmpty else { return nil }
        var i = start
        while i + markerChars.count <= end {
            if chars[i] == "\\" { i += 2; continue }
            if hasPrefix(chars, at: i, end: end, marker: marker) { return i }
            i += 1
        }
        return nil
    }

    private static func resolve(_ destination: String, baseURL: URL?) -> URL? {
        let trimmed = destination.trimmingCharacters(in: .whitespaces)
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        guard let baseURL else { return nil }
        return URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
    }
}
