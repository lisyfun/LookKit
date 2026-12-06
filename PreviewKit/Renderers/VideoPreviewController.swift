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
    /// 分片在整段视频里的起始时间，用于切回完整时间轴时定位。
    private var segmentOffsets: [AVPlayerItem: Double] = [:]

    /// 分片转码阶段的自绘控制条：系统播放器的进度条只认得当前 2 秒分片，
    /// 用已知的整段时长画一条完整时间轴。
    private let controlBar = NSVisualEffectView()
    private let playButton = NSButton()
    private let positionSlider = NSSlider()
    private let timeLabel = NSTextField(labelWithString: "0:00 / 0:00")
    private var positionTimer: Timer?
    private var previewDuration: Double = 0
    private var transcodedEnd: Double = 0
    private var transcodeSegments: [(url: URL, start: Double, duration: Double)] = []
    private var segmentItems: [URL: AVPlayerItem] = [:]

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

        controlBar.material = .hudWindow
        controlBar.blendingMode = .withinWindow
        controlBar.state = .active
        controlBar.wantsLayer = true
        controlBar.layer?.cornerRadius = 12
        controlBar.translatesAutoresizingMaskIntoConstraints = false
        controlBar.isHidden = true

        playButton.image = NSImage(systemSymbolName: "pause.fill", accessibilityDescription: "暂停")
        playButton.isBordered = false
        playButton.target = self
        playButton.action = #selector(togglePlayback)
        playButton.contentTintColor = .white
        playButton.translatesAutoresizingMaskIntoConstraints = false
        playButton.widthAnchor.constraint(equalToConstant: 24).isActive = true

        positionSlider.minValue = 0
        positionSlider.maxValue = 1
        positionSlider.doubleValue = 0
        positionSlider.controlSize = .small
        positionSlider.isContinuous = true
        positionSlider.target = self
        positionSlider.action = #selector(sliderChanged)
        positionSlider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        positionSlider.translatesAutoresizingMaskIntoConstraints = false
        positionSlider.widthAnchor.constraint(equalToConstant: 360).isActive = true

        timeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        timeLabel.textColor = .white.withAlphaComponent(0.85)

        let controlStack = NSStackView(views: [playButton, positionSlider, timeLabel])
        controlStack.orientation = .horizontal
        controlStack.spacing = 10
        controlStack.alignment = .centerY
        controlStack.translatesAutoresizingMaskIntoConstraints = false
        controlBar.addSubview(controlStack)
        container.addSubview(controlBar)

        NSLayoutConstraint.activate([
            playerView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            playerView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            playerView.topAnchor.constraint(equalTo: container.topAnchor),
            playerView.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            statusStack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            statusStack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            statusStack.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            statusStack.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24),

            controlBar.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            controlBar.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -16),
            controlBar.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: 24),
            controlBar.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -24),
            controlBar.widthAnchor.constraint(lessThanOrEqualToConstant: 620),

            controlStack.leadingAnchor.constraint(equalTo: controlBar.leadingAnchor, constant: 12),
            controlStack.trailingAnchor.constraint(equalTo: controlBar.trailingAnchor, constant: -12),
            controlStack.topAnchor.constraint(equalTo: controlBar.topAnchor, constant: 8),
            controlStack.bottomAnchor.constraint(equalTo: controlBar.bottomAnchor, constant: -8)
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
            let probed = FfmpegTranscode.probeDuration(of: url)
            if probed > 0 {
                totalSeconds = min(totalSeconds, probed)
            } else if let duration = try? await AVURLAsset(url: url).load(.duration) {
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
            var segments: [URL] = []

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
                    segments.append(segment)

                    lastItem = await MainActor.run {
                        guard let self else { return nil }
                        if self.queuePlayer == nil {
                            self.debugOutcome("segments")
                            self.startQueuePlayback(totalSeconds: totalSeconds)
                        }
                        return self.appendSegment(segment, start: start, duration: duration)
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
                if !segments.isEmpty {
                    self?.installFullTimeline(segments: segments)
                }
            }
        }
    }

    private static func isPlayable(_ url: URL) async -> Bool {
        (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
    }

    /// 调试用：记录视频预览走了哪条路径，便于确认转封装是否真的生效。
    private func debugOutcome(_ outcome: String) {
        #if DEBUG
        guard let directory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return }
        try? outcome.write(
            to: directory.appendingPathComponent("lookkit-video-outcome.txt"),
            atomically: true,
            encoding: .utf8
        )
        #endif
    }

    // MARK: - 播放

    private func startPlayback(_ url: URL) {
        statusStack.isHidden = true
        playerView.isHidden = false
        playerView.controlsStyle = .floating

        let item = AVPlayerItem(url: url)
        let player = AVPlayer(playerItem: item)
        player.actionAtItemEnd = .pause
        self.player = player
        playerView.player = player
        player.play()

        registerEndRewind(for: item)
    }

    /// 分片转码时使用：先把队列播放器搭好，之后转好一段插入一段。
    /// 系统播放器的进度条只认当前分片，所以这一阶段换用自绘的整段进度条。
    private func startQueuePlayback(totalSeconds: Double) {
        statusStack.isHidden = true
        playerView.isHidden = false
        playerView.controlsStyle = .none

        previewDuration = max(totalSeconds, 0.01)
        positionSlider.minValue = 0
        positionSlider.maxValue = previewDuration
        timeLabel.stringValue = "0:00 / \(Self.timeString(previewDuration))"
        controlBar.isHidden = false

        let queue = AVQueuePlayer()
        // 注意：不能设 actionAtItemEnd = .pause，否则每个分片播完都会停住。
        queuePlayer = queue
        player = queue
        playerView.player = queue
        queue.play()

        updatePlayState()
        startPositionTimer()
    }

    @discardableResult
    private func appendSegment(_ url: URL, start: Double, duration: Double) -> AVPlayerItem {
        let item = AVPlayerItem(url: url)
        segmentOffsets[item] = start
        segmentItems[url] = item
        transcodeSegments.append((url: url, start: start, duration: duration))
        transcodedEnd = max(transcodedEnd, start + duration)

        let wasEmpty = queuePlayer?.items().isEmpty ?? true
        queuePlayer?.insert(item, after: nil)
        // 第一段插入时启动播放；用户手动暂停后继续转码不应把播放恢复。
        if wasEmpty {
            queuePlayer?.play()
        }
        return item
    }

    // MARK: - 整段进度条

    private func startPositionTimer() {
        positionTimer?.invalidate()
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.updatePositionUI()
        }
        RunLoop.main.add(timer, forMode: .common)
        positionTimer = timer
    }

    private func stopPositionTimer() {
        positionTimer?.invalidate()
        positionTimer = nil
    }

    /// 当前播放位置换算到整段视频的时间轴。
    private func currentPosition() -> Double {
        if queuePlayer == nil {
            let seconds = player?.currentTime().seconds ?? 0
            return seconds.isFinite ? seconds : 0
        }
        guard let item = queuePlayer?.currentItem else { return 0 }
        let base = segmentOffsets[item] ?? 0
        let within = item.currentTime().seconds
        return base + (within.isFinite ? within : 0)
    }

    private func updatePositionUI() {
        guard !controlBar.isHidden else { return }
        // 用户正按住进度条拖动时不要用播放位置覆盖滑块。
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let position = min(max(currentPosition(), 0), previewDuration)
        positionSlider.doubleValue = position
        timeLabel.stringValue = "\(Self.timeString(position)) / \(Self.timeString(previewDuration))"
        updatePlayState()
    }

    private func updatePlayState() {
        let playing = (player?.rate ?? 0) > 0
        playButton.image = NSImage(
            systemSymbolName: playing ? "pause.fill" : "play.fill",
            accessibilityDescription: playing ? "暂停" : "播放"
        )
    }

    @objc private func togglePlayback() {
        guard let player else { return }
        if player.rate == 0 {
            player.play()
        } else {
            player.pause()
        }
        updatePlayState()
    }

    @objc private func sliderChanged(_ sender: NSSlider) {
        timeLabel.stringValue = "\(Self.timeString(sender.doubleValue)) / \(Self.timeString(previewDuration))"
        // 拖动过程中只更新标签，松开鼠标后再真正跳转，避免连续重建队列。
        let dragging = NSEvent.pressedMouseButtons != 0
        if dragging {
            return
        }
        performSeek(to: sender.doubleValue)
    }

    private func performSeek(to target: Double) {
        let clamped = min(max(target, 0), previewDuration)
        if queuePlayer == nil, let player {
            debugOutcome("seek-full \(String(format: "%.1f", clamped))")
            player.seek(
                to: CMTime(seconds: clamped, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
            return
        }
        seekSegmented(to: clamped)
    }

    /// 分片阶段跳转：只能跳到已经转好的部分，从目标分片重建队列。
    private func seekSegmented(to target: Double) {
        guard let queue = queuePlayer, !transcodeSegments.isEmpty else { return }
        let clamped = min(max(target, 0), max(transcodedEnd - 0.1, 0))
        guard let index = transcodeSegments.firstIndex(where: { clamped < $0.start + $0.duration }) else {
            return
        }
        debugOutcome("seek-queue \(String(format: "%.1f", clamped))")
        let segment = transcodeSegments[index]
        let within = max(clamped - segment.start, 0)
        let wasPlaying = queue.rate != 0

        queue.pause()
        queue.removeAllItems()
        for info in transcodeSegments[index...] {
            if let item = segmentItems[info.url] {
                queue.insert(item, after: nil)
            }
        }
        queue.seek(
            to: CMTime(seconds: within, preferredTimescale: 600),
            toleranceBefore: .zero,
            toleranceAfter: .zero
        )
        if wasPlaying {
            queue.play()
        }
        updatePlayState()
    }

    private static func timeString(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0).rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: - 完整时间轴

    /// 所有分片转完后，把它们合成一条时间轴，播放器的进度条就变成整段视频的时长。
    private func installFullTimeline(segments: [URL]) {
        guard queuePlayer != nil else { return }
        Task.detached { [weak self] in
            let composition = AVMutableComposition()
            guard let videoTrack = composition.addMutableTrack(
                withMediaType: .video,
                preferredTrackID: kCMPersistentTrackID_Invalid
            ) else {
                return
            }
            let audioTrack = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid
            )

            var cursor = CMTime.zero
            for url in segments {
                let asset = AVURLAsset(url: url)
                guard let duration = try? await asset.load(.duration) else { continue }
                if let track = try? await asset.loadTracks(withMediaType: .video).first {
                    try? videoTrack.insertTimeRange(
                        CMTimeRange(start: .zero, duration: duration),
                        of: track,
                        at: cursor
                    )
                }
                if let track = try? await asset.loadTracks(withMediaType: .audio).first,
                   let audioTrack {
                    try? audioTrack.insertTimeRange(
                        CMTimeRange(start: .zero, duration: duration),
                        of: track,
                        at: cursor
                    )
                }
                cursor = CMTimeAdd(cursor, duration)
            }

            guard cursor > .zero else { return }
            await MainActor.run {
                self?.swapToFullTimeline(composition)
            }
        }
    }

    /// 用完整时间轴替换分片队列，并停在原来的播放位置继续播。
    private func swapToFullTimeline(_ composition: AVMutableComposition) {
        guard let queue = queuePlayer, let sourceItem = queue.currentItem else { return }

        // 当前播放位置 = 当前分片的起始偏移 + 分片内已播时间。
        let base = segmentOffsets[sourceItem] ?? 0
        let within = sourceItem.currentTime().seconds
        var target = base + (within.isFinite ? within : 0)
        let total = composition.duration.seconds
        if total.isFinite, total > 0 {
            target = min(max(target, 0), max(total - 0.2, 0))
        }
        let wasPlaying = queue.rate != 0

        let asset = (composition.copy() as? AVAsset) ?? composition
        let item = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: item)
        newPlayer.actionAtItemEnd = .pause

        queue.pause()
        queue.removeAllItems()
        queuePlayer = nil
        segmentOffsets.removeAll()
        segmentItems.removeAll()
        transcodeSegments.removeAll()
        transcodedEnd = 0

        player = newPlayer
        playerView.player = newPlayer
        // 整段时长到手，换回系统播放器控件。
        playerView.controlsStyle = .floating
        controlBar.isHidden = true
        stopPositionTimer()
        debugOutcome("timeline")
        if target > 0.05 {
            newPlayer.seek(
                to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: .zero
            )
        }
        if wasPlaying {
            newPlayer.play()
        }
        registerEndRewind(for: item)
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
        controlBar.isHidden = true
        stopPositionTimer()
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
        controlBar.isHidden = true
        stopPositionTimer()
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
        stopPositionTimer()
        queuePlayer?.removeAllItems()
        if let outputURL {
            try? FileManager.default.removeItem(at: outputURL)
        }
        if let segmentDirectory {
            try? FileManager.default.removeItem(at: segmentDirectory)
        }
    }
}
