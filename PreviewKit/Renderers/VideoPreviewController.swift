import AVFoundation
import AVKit
import AppKit

/// 常见冷门视频（MKV / WebM / AVI）的预览。
/// 先用 AVFoundation 直接播放；不行就用内置的 libavformat 无损转封装成 MP4，
/// 再交给 AVPlayerView 播放。不解码画面，所以不依赖外部 ffmpeg 进程。
final class VideoPreviewController: NSViewController, DeferredPreviewContentController {

    private let playerView = AVPlayerView()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let progressBar = NSProgressIndicator()
    private let statusStack = NSStackView()

    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var outputURL: URL?
    private var sourceURL: URL?
    private var queuePlayer: AVQueuePlayer?
    private var segmentDirectory: URL?

    override func loadView() {
        let container = NSView()
        container.wantsLayer = true

        playerView.translatesAutoresizingMaskIntoConstraints = false
        playerView.controlsStyle = .floating
        playerView.videoGravity = .resizeAspect
        playerView.allowsPictureInPicturePlayback = false
        playerView.updatesNowPlayingInfoCenter = false
        playerView.isHidden = true
        container.addSubview(playerView)

        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isDisplayedWhenStopped = false

        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        progressBar.doubleValue = 0
        progressBar.controlSize = .small
        progressBar.isHidden = true
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.widthAnchor.constraint(equalToConstant: 320).isActive = true

        statusLabel.alignment = .center
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 13)
        statusLabel.maximumNumberOfLines = 6
        statusLabel.lineBreakMode = .byTruncatingTail
        statusLabel.preferredMaxLayoutWidth = 420

        statusStack.orientation = .vertical
        statusStack.alignment = .centerX
        statusStack.spacing = 10
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        statusStack.addArrangedSubview(spinner)
        statusStack.addArrangedSubview(progressBar)
        statusStack.addArrangedSubview(statusLabel)
        statusStack.isHidden = true
        container.addSubview(statusStack)

        NSLayoutConstraint.activate([
            playerView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            playerView.topAnchor.constraint(equalTo: container.topAnchor),
            playerView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            statusStack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            statusStack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            statusStack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            statusStack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24)
        ])

        view = container
    }

    func prepare(url: URL, completion: @escaping (Error?) -> Void) {
        sourceURL = url
        showStatus("正在准备视频预览…\n\(url.lastPathComponent)")

        // Quick Look 会等这个回调之后才显示界面，所以先返回成功，
        // 后续的检测、转封装、转码都在后台进行，状态直接画在已显示的界面上。
        completion(nil)

        Task.detached { [weak self] in
            let playable = (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
            if playable {
                await MainActor.run {
                    self?.debugOutcome("direct")
                    self?.startPlayback(url)
                }
                return
            }

            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("LookKitVideo", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            // 第一步：无损转封装。能装进 MP4 的编码（H.264/HEVC/MPEG-4）到这里就结束了。
            var remuxed: URL?
            do {
                let output = try FfmpegRemux.makePlayableCopy(of: url, in: directory)
                if await Self.isPlayable(output) {
                    await MainActor.run {
                        self?.outputURL = output
                        self?.debugOutcome("remux")
                        self?.startPlayback(output)
                    }
                    return
                }
                remuxed = output
            } catch {
                // MP4 装不下这种编码（VP9/AV1/Xvid 等），直接走转码。
            }
            if let remuxed {
                try? FileManager.default.removeItem(at: remuxed)
            }

            // 第二步：解码后重新编码为 H.264 + AAC，按 2 秒切段，转一段播一段。
            var totalSeconds = FfmpegTranscode.maxSeconds
            if let duration = try? await AVURLAsset(url: url).load(.duration) {
                let seconds = duration.seconds
                if seconds.isFinite && seconds > 0 {
                    totalSeconds = min(totalSeconds, seconds)
                }
            }

            let segmentDirectory = directory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                try FileManager.default.createDirectory(
                    at: segmentDirectory,
                    withIntermediateDirectories: true
                )
            } catch {
                await MainActor.run { self?.showMessage("无法创建临时目录") }
                return
            }
            await MainActor.run {
                self?.segmentDirectory = segmentDirectory
                self?.showTranscodeProgress(seconds: 0, total: totalSeconds)
            }

            let segmentLength = FfmpegTranscode.segmentSeconds
            var start = 0.0
            var lastItem: AVPlayerItem?

            while start < totalSeconds {
                let duration = min(segmentLength, totalSeconds - start)
                do {
                    let segment = try FfmpegTranscode.makeSegment(
                        of: url,
                        in: segmentDirectory,
                        start: start,
                        duration: duration
                    ) { seconds in
                        Task { @MainActor [weak self] in
                            self?.showTranscodeProgress(seconds: seconds, total: totalSeconds)
                        }
                    }

                    lastItem = await MainActor.run {
                        guard let self else { return nil }
                        if self.queuePlayer == nil {
                            self.debugOutcome("segments")
                            self.startQueuePlayback()
                        }
                        return self.appendSegment(segment)
                    }
                } catch {
                    let message = (error as? FfmpegTranscode.Failure)?.message ?? error.localizedDescription
                    await MainActor.run {
                        self?.debugOutcome("failed: \(message)")
                        if self?.queuePlayer == nil {
                            self?.showMessage("无法用 ffmpeg 处理此视频\n\(message)")
                        } else {
                            self?.player?.pause()
                        }
                    }
                    return
                }
                start += duration
            }

            await MainActor.run {
                if let lastItem {
                    self?.registerEndRewind(for: lastItem)
                }
            }
        }
    }

    private static func isPlayable(_ url: URL) async -> Bool {
        (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
    }

    #if DEBUG
    /// 调试用：记录视频预览走了哪条路径，便于确认转封装是否真的生效。
    private func debugOutcome(_ outcome: String) {
        guard let directory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return }
        try? outcome.write(
            to: directory.appendingPathComponent("lookkit-video-outcome.txt"),
            atomically: true,
            encoding: .utf8
        )
    }
    #endif

    // MARK: - 播放

    private func startPlayback(_ url: URL) {
        statusStack.isHidden = true
        playerView.isHidden = false

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause
        self.player = player
        playerView.player = player
        player.play()

        registerEndRewind(for: item)
    }

    /// 分片转码时使用：先把队列播放器搭好，之后转好一段插入一段。
    private func startQueuePlayback() {
        statusStack.isHidden = true
        playerView.isHidden = false

        let queue = AVQueuePlayer()
        // 注意：不能设 actionAtItemEnd = .pause，否则每个分片播完都会停住。
        queuePlayer = queue
        player = queue
        playerView.player = queue
        queue.play()
    }

    @discardableResult
    private func appendSegment(_ url: URL) -> AVPlayerItem {
        let item = AVPlayerItem(url: url)
        queuePlayer?.insert(item, after: nil)
        if queuePlayer?.rate == 0 {
            queuePlayer?.play()
        }
        return item
    }

    private func registerEndRewind(for item: AVPlayerItem) {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("AVPlayerItemDidPlayToEndTimeNotification"),
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.player?.seek(to: .zero)
            self?.player?.pause()
        }
    }

    // MARK: - 状态

    private func showStatus(_ text: String) {
        progressBar.isHidden = true
        playerView.isHidden = true
        spinner.isHidden = false
        spinner.startAnimation(nil)
        statusLabel.stringValue = text
        statusLabel.textColor = .secondaryLabelColor
        statusStack.isHidden = false
    }

    /// 转码进度：换掉转圈，显示确定进度条。已经开播后不再更新。
    private func showTranscodeProgress(seconds: Double, total: Double) {
        guard player == nil else { return }
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        playerView.isHidden = true
        progressBar.isHidden = false
        progressBar.maxValue = max(total, 1)
        progressBar.doubleValue = min(max(seconds, 0), progressBar.maxValue)
        statusLabel.stringValue = "正在用 ffmpeg 转码（最多前 \(Int(total.rounded())) 秒）…\n已处理 \(Int(seconds)) 秒 · \(sourceURL?.lastPathComponent ?? "")"
        statusLabel.textColor = .secondaryLabelColor
        statusStack.isHidden = false
    }

    private func showMessage(_ text: String) {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        progressBar.isHidden = true
        playerView.isHidden = true
        statusLabel.stringValue = text
        statusLabel.textColor = .secondaryLabelColor
        statusStack.isHidden = false
    }

    // MARK: - 清理

    override func viewWillDisappear() {
        super.viewWillDisappear()
        player?.pause()
    }

    deinit {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        player?.pause()
        queuePlayer?.removeAllItems()
        if let outputURL {
            try? FileManager.default.removeItem(at: outputURL)
        }
        if let segmentDirectory {
            try? FileManager.default.removeItem(at: segmentDirectory)
        }
    }
}
