import AppKit

/// Markdown 预览：用 NSTextView 直接渲染 NSAttributedString。
/// 不用 WKWebView —— Quick Look 扩展沙盒里 WebKit 的 GPU / WebContent 进程会被终止，
/// 页面加载后是空白。外观与源码 / 纯文本预览共用同一套容器。
final class MarkdownPreviewController: TextPreviewController {

    override func prepare(url: URL) throws {
        let data = try readPreviewData(url, limit: 8 * 1024 * 1024)
        guard !data.isEmpty else {
            throw PreviewError.unreadable(url.lastPathComponent)
        }
        let text = decodeText(data)
        let attributed = MarkdownTextRenderer.render(text, baseURL: url.deletingLastPathComponent())
        textView.textStorage?.setAttributedString(attributed)
        pinToTop()
    }
}
