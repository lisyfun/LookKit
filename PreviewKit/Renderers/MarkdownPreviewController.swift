import AppKit

/// Markdown 预览：用 NSTextView 直接渲染 NSAttributedString。
/// 不用 WKWebView —— Quick Look 扩展沙盒里 WebKit 的 GPU / WebContent 进程会被终止，
/// 页面加载后是空白。
final class MarkdownPreviewController: NSViewController, PreviewContentController {

    private let scrollView = NSScrollView()
    private let textView = NSTextView()

    override func loadView() {
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 28, height: 26)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        textView.autoresizingMask = [.width]

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.autohidesScrollers = true

        view = scrollView
    }

    func prepare(url: URL) throws {
        let data = try readPreviewData(url, limit: 8 * 1024 * 1024)
        guard !data.isEmpty else {
            throw PreviewError.unreadable(url.lastPathComponent)
        }
        let text = decodeText(data)
        let attributed = MarkdownTextRenderer.render(text, baseURL: url.deletingLastPathComponent())
        textView.textStorage?.setAttributedString(attributed)
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
    }
}
