import AppKit

enum SyntaxHighlighter {

    static func highlight(_ code: String, language: SyntaxLanguage) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2.5

        let result = NSMutableAttributedString(
            string: code,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ]
        )

        let ns = code as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        guard fullRange.length > 0 else { return result }
        // 超大文本跳过正则高亮，直接显示纯文本，避免打开时卡死。
        guard ns.length <= 500_000 else { return result }

        var protected: [NSRange] = []

        func paint(_ range: NSRange, _ color: NSColor, protect: Bool) {
            result.addAttribute(.foregroundColor, value: color, range: range)
            if protect {
                protected.append(range)
            }
        }

        // 行注释
        if let marker = language.lineComment, !marker.isEmpty {
            let pattern = NSRegularExpression.escapedPattern(for: marker) + "[^\\n]*"
            if let regex = try? NSRegularExpression(pattern: pattern) {
                for match in regex.matches(in: code, range: fullRange) {
                    paint(match.range, .systemGreen, protect: true)
                }
            }
        }

        // 块注释
        if language.hasBlockComments {
            if let regex = try? NSRegularExpression(pattern: "/\\*[\\s\\S]*?\\*/") {
                for match in regex.matches(in: code, range: fullRange) {
                    paint(match.range, .systemGreen, protect: true)
                }
            }
        }

        // 字符串
        if let regex = try? NSRegularExpression(
            pattern: #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'"#
        ) {
            for match in regex.matches(in: code, range: fullRange) {
                if intersectsProtected(match.range, protected) { continue }
                paint(match.range, .systemRed, protect: true)
            }
        }

        // 数字
        if let regex = try? NSRegularExpression(
            pattern: "\\b(?:0x[0-9A-Fa-f]+|\\d+(?:\\.\\d+)?)\\b"
        ) {
            for match in regex.matches(in: code, range: fullRange) {
                if intersectsProtected(match.range, protected) { continue }
                paint(match.range, .systemBlue, protect: false)
            }
        }

        // 关键字
        if !language.keywords.isEmpty {
            let alternatives = language.keywords
                .sorted()
                .map { NSRegularExpression.escapedPattern(for: $0) }
                .joined(separator: "|")
            if let regex = try? NSRegularExpression(pattern: "\\b(?:\(alternatives))\\b") {
                for match in regex.matches(in: code, range: fullRange) {
                    if intersectsProtected(match.range, protected) { continue }
                    paint(match.range, .systemPink, protect: false)
                }
            }
        }

        return result
    }

    private static func intersectsProtected(_ range: NSRange, _ protected: [NSRange]) -> Bool {
        protected.contains { NSIntersectionRange($0, range).length > 0 }
    }
}
