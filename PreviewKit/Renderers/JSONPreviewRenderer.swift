import AppKit

/// JSON 预览：先校验并格式化成带缩进的多行文本，再做一次线性扫描着色。
/// 压缩成一行的 JSON 直接交给 NSTextView 会因为超长单行排版而卡死，
/// 逐条正则着色对几十万个字符串也会呈平方级变慢。
enum JSONPreviewRenderer {

    private static let fontSize: CGFloat = 12.5

    private static let trueUnits: [unichar] = [0x74, 0x72, 0x75, 0x65]      // true
    private static let falseUnits: [unichar] = [0x66, 0x61, 0x6C, 0x73, 0x65] // false
    private static let nullUnits: [unichar] = [0x6E, 0x75, 0x6C, 0x6C]      // null

    private static func matches(_ units: [unichar], in string: NSString, at location: Int, length: Int) -> Bool {
        guard location + units.count <= length else { return false }
        for (offset, unit) in units.enumerated() where string.character(at: location + offset) != unit {
            return false
        }
        return true
    }

    static func render(_ text: String) -> NSAttributedString? {
        let cleaned = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        guard let data = cleaned.data(using: .utf8),
              (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil else {
            return nil
        }
        let pretty = prettyPrinted(cleaned)
        return highlighted(pretty)
    }

    // MARK: - 格式化

    private static func prettyPrinted(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var output = String()
        output.reserveCapacity(scalars.count + scalars.count / 2)

        var indent = 0
        var index = 0
        var inString = false
        var escaped = false

        func nextNonSpace(_ start: Int) -> Int? {
            var i = start
            while i < scalars.count {
                let scalar = scalars[i]
                if scalar == " " || scalar == "\n" || scalar == "\t" || scalar == "\r" {
                    i += 1
                } else {
                    return i
                }
            }
            return nil
        }

        func appendIndent(_ level: Int) {
            output.append("\n")
            output.append(String(repeating: "  ", count: level))
        }

        while index < scalars.count {
            let scalar = scalars[index]

            if inString {
                output.unicodeScalars.append(scalar)
                if escaped {
                    escaped = false
                } else if scalar == "\\" {
                    escaped = true
                } else if scalar == "\"" {
                    inString = false
                }
                index += 1
                continue
            }

            switch scalar {
            case "\"":
                inString = true
                output.unicodeScalars.append(scalar)
            case "{", "[":
                output.unicodeScalars.append(scalar)
                let close: UnicodeScalar = scalar == "{" ? "}" : "]"
                if let next = nextNonSpace(index + 1), scalars[next] == close {
                    output.unicodeScalars.append(close)
                    index = next
                } else {
                    indent += 1
                    appendIndent(indent)
                }
            case "}", "]":
                indent = max(indent - 1, 0)
                appendIndent(indent)
                output.unicodeScalars.append(scalar)
            case ",":
                output.unicodeScalars.append(scalar)
                appendIndent(indent)
            case ":":
                output.append(": ")
            case " ", "\n", "\t", "\r":
                break
            default:
                output.unicodeScalars.append(scalar)
            }
            index += 1
        }
        return output
    }

    // MARK: - 着色

    private static func highlighted(_ text: String) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3

        let result = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: NSColor.labelColor,
                .paragraphStyle: paragraph
            ]
        )
        let ns = text as NSString
        let length = ns.length
        guard length > 0 else { return result }

        let keyColor = NSColor.systemBlue
        let stringColor = NSColor.systemRed
        let numberColor = NSColor.systemPurple
        let literalColor = NSColor.systemPink
        let punctuationColor = NSColor.secondaryLabelColor

        func isSpace(_ code: unichar) -> Bool {
            code == 0x20 || code == 0x0A || code == 0x09 || code == 0x0D
        }

        result.beginEditing()
        var i = 0
        while i < length {
            let code = ns.character(at: i)

            // 字符串：结束引号后看下一个非空白字符是不是冒号，来决定是键还是值。
            if code == 0x22 { // "
                var j = i + 1
                var escaped = false
                while j < length {
                    let next = ns.character(at: j)
                    if escaped {
                        escaped = false
                    } else if next == 0x5C { // backslash
                        escaped = true
                    } else if next == 0x22 {
                        break
                    }
                    j += 1
                }
                let end = min(j + 1, length)
                var look = end
                while look < length, isSpace(ns.character(at: look)) { look += 1 }
                let isKey = look < length && ns.character(at: look) == 0x3A // :
                result.addAttribute(
                    .foregroundColor,
                    value: isKey ? keyColor : stringColor,
                    range: NSRange(location: i, length: end - i)
                )
                i = end
                continue
            }

            // 数字
            if code == 0x2D || (code >= 0x30 && code <= 0x39) { // - 或 0-9
                var j = i + 1
                while j < length {
                    let next = ns.character(at: j)
                    let isDigit = next >= 0x30 && next <= 0x39
                    let isNumberPart = isDigit || next == 0x2E || next == 0x2B || next == 0x2D
                        || next == 0x65 || next == 0x45 // e E
                    if isNumberPart { j += 1 } else { break }
                }
                result.addAttribute(.foregroundColor, value: numberColor, range: NSRange(location: i, length: j - i))
                i = j
                continue
            }

            // true / false / null（逐字符比较，避免 substring 复制剩余全文）
            if code == 0x74 || code == 0x66 || code == 0x6E { // t f n
                let literal: [unichar]?
                if Self.matches(Self.trueUnits, in: ns, at: i, length: length) { literal = Self.trueUnits }
                else if Self.matches(Self.falseUnits, in: ns, at: i, length: length) { literal = Self.falseUnits }
                else if Self.matches(Self.nullUnits, in: ns, at: i, length: length) { literal = Self.nullUnits }
                else { literal = nil }
                if let literal {
                    result.addAttribute(
                        .foregroundColor,
                        value: literalColor,
                        range: NSRange(location: i, length: literal.count)
                    )
                    i += literal.count
                    continue
                }
            }

            // 标点
            switch code {
            case 0x7B, 0x7D, 0x5B, 0x5D, 0x2C, 0x3A: // { } [ ] , :
                result.addAttribute(.foregroundColor, value: punctuationColor, range: NSRange(location: i, length: 1))
            default:
                break
            }
            i += 1
        }
        result.endEditing()
        return result
    }
}
