import AVFoundation
import AVKit
import AppKit

/// 冷门视频格式（MKV / WebM / AVI / WMV / FLV 等）的预览。
/// 先用 AVFoundation 直接播放；不行就用内置的 libavformat 无损转封装成 MP4，
/// 再交给 AVPlayerView 播放。不解码画面，所以不依赖外部 ffmpeg 进程。
final class VideoPreviewController: NSViewController, DeferredPreviewContentController {

    private let playerView = AVPlayerView()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let statusStack = NSStackView()

    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var outputURL: URL?
    private var finished = false

    override func loadView() {
        let container = NSView()
        container.wantsLayer = true

        playerView.translatesAutoresizingMaskIntoConstraints = false
        playerView.controlsStyle = .floating
        playerView.videoGravity = .resizeAspect
        playerView.allowsPictureInPicturePlayback = false
        playerView.updatesNowPlayingInfoCenter = false
        container.addSubview(playerView)

        spinner.style = .spinning
        spinner.controlSize = .regular
        spinner.isDisplayedWhenStopped = false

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
        showStatus("正在准备视频预览…\n\(url.lastPathComponent)")

        Task.detached { [weak self] in
            let playable = (try? await AVURLAsset(url: url).load(.isPlayable)) ?? false
            if playable {
                await MainActor.run {
                    self?.startPlayback(url)
                    self?.finish(nil, completion: completion)
                }
                return
            }

            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("LookKitVideo", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            do {
                let output = try FfmpegRemux.makePlayableCopy(of: url, in: directory)
                let outputPlayable = (try? await AVURLAsset(url: output).load(.isPlayable)) ?? false

                await MainActor.run {
                    self?.outputURL = output
                    if outputPlayable {
                        self?.startPlayback(output)
                        self?.finish(nil, completion: completion)
                    } else {
                        self?.showMessage(
                            "已用 ffmpeg 转封装成功，但系统仍无法解码其中的编码格式。\n可以试试系统中的其他播放器。"
                        )
                        self?.finish(nil, completion: completion)
                    }
                }
            } catch {
                let message = (error as? FfmpegRemux.Failure)?.message ?? error.localizedDescription
                await MainActor.run {
                    self?.showMessage("无法用 ffmpeg 处理此视频\n\(message)")
                    self?.finish(nil, completion: completion)
                }
            }
        }
    }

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
        statusLabel.stringValue = text
        statusLabel.textColor = .secondaryLabelColor
        statusStack.isHidden = false
        spinner.isHidden = false
        spinner.startAnimation(nil)
    }

    private func showMessage(_ text: String) {
        spinner.stopAnimation(nil)
        spinner.isHidden = true
        playerView.isHidden = true
        statusLabel.stringValue = text
        statusLabel.textColor = .secondaryLabelColor
        statusStack.isHidden = false
    }

    private func finish(_ error: Error?, completion: @escaping (Error?) -> Void) {
        guard !finished else { return }
        finished = true
        completion(error)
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
        if let outputURL {
            try? FileManager.default.removeItem(at: outputURL)
        }
    }
}
