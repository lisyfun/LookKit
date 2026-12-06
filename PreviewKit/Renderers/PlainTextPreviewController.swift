import AppKit

class TextPreviewController: NSViewController, PreviewContentController {

    // TextKit 2：大文件只排版可见区域，长文本打开更快。
    let textView = NSTextView(usingTextLayoutManager: true)
    private let scrollView = NSScrollView()

    /// 打开后的短时间内允许自动把滚动位置拉回顶部。
    private var pinDeadline = Date.distantPast
    private var userDidScroll = false
    private var boundsObservation: NSKeyValueObservation?
    private var liveScrollObserver: NSObjectProtocol?

    deinit {
        if let liveScrollObserver {
            NotificationCenter.default.removeObserver(liveScrollObserver)
        }
    }

    override func loadView() {
        let container = NSView()

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.borderType = .noBorder

        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        textView.textColor = .labelColor
        textView.isRichText = true
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.textContainerInset = NSSize(width: 22, height: 20)
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        scrollView.documentView = textView
        container.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        view = container

        // Quick Look 宿主在窗口尺寸变化/动画期间会把滚动位置挪到中间，
        // 刚打开的一小段时间里把非用户操作造成的偏移拉回顶部。
        boundsObservation = scrollView.contentView.observe(\.bounds, options: [.new]) { [weak self] _, change in
            guard let self,
                  let bounds = change.newValue,
                  bounds.origin.y > 0.5,
                  !self.userDidScroll,
                  Date() < self.pinDeadline else { return }
            self.scrollView.contentView.scroll(to: .zero)
        }
        liveScrollObserver = NotificationCenter.default.addObserver(
            forName: NSScrollView.willStartLiveScrollNotification,
            object: scrollView,
            queue: .main
        ) { [weak self] _ in
            self?.userDidScroll = true
        }
    }

    func prepare(url: URL) throws {
        let data = try readPreviewData(url)
        textView.string = decodeText(data)
        pinToTop()
    }

    /// 设置内容后 NSTextView 会把插入点留在文末，导致预览一打开就停在半中间。
    /// 每次换内容都把光标和滚动位置复位到开头。
    func pinToTop() {
        userDidScroll = false
        pinDeadline = Date().addingTimeInterval(3)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scrollRangeToVisible(NSRange(location: 0, length: 0))
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }
}
