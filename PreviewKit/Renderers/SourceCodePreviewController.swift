import AppKit

final class SourceCodePreviewController: TextPreviewController {

    override func prepare(url: URL) throws {
        let data = try readPreviewData(url, limit: 2 * 1024 * 1024)
        if data.starts(with: Data("bplist00".utf8)) {
            textView.string = "二进制格式的 plist，暂不支持文本预览。"
            pinToTop()
            return
        }
        let code = decodeText(data)

        // JSON 单独处理：格式化缩进 + 线性着色，避免超长单行和大量正则匹配带来的卡顿。
        if url.pathExtension.lowercased() == "json",
           let rendered = JSONPreviewRenderer.render(code) {
            textView.textStorage?.setAttributedString(rendered)
            pinToTop()
            return
        }

        let language = SyntaxLanguage(fileExtension: url.pathExtension)
        textView.textStorage?.setAttributedString(
            SyntaxHighlighter.highlight(code, language: language)
        )
        pinToTop()
    }
}
