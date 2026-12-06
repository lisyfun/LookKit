import AppKit

final class SourceCodePreviewController: TextPreviewController {

    override func prepare(url: URL) throws {
        let data = try readPreviewData(url, limit: 2 * 1024 * 1024)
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
