import AppKit

final class SourceCodePreviewController: TextPreviewController {

    override func prepare(url: URL) throws {
        let data = try readPreviewData(url, limit: 2 * 1024 * 1024)
        let code = decodeText(data)
        let language = SyntaxLanguage(fileExtension: url.pathExtension)
        textView.textStorage?.setAttributedString(
            SyntaxHighlighter.highlight(code, language: language)
        )
    }
}
