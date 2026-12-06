import AppKit
import WebKit

final class MarkdownPreviewController: NSViewController, PreviewContentController {

    private let webView: WKWebView

    override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        webView.underPageBackgroundColor = .windowBackgroundColor
        webView.allowsMagnification = true
        view = webView
    }

    func prepare(url: URL) throws {
        let data = try readPreviewData(url, limit: 8 * 1024 * 1024)
        guard !data.isEmpty else {
            throw PreviewError.unreadable(url.lastPathComponent)
        }
        let text = decodeText(data)
        let html = MarkdownRenderer.html(from: text, title: url.lastPathComponent)
        webView.loadHTMLString(html, baseURL: url.deletingLastPathComponent())
    }
}
