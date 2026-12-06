import Foundation

private final class TranscodeProgressBox {
    let handler: (Double) -> Void

    init(_ handler: @escaping (Double) -> Void) {
        self.handler = handler
    }
}

private func lookkitTranscodeProgress(_ seconds: Double, _ opaque: UnsafeMutableRawPointer?) {
    guard let opaque else { return }
    Unmanaged<TranscodeProgressBox>.fromOpaque(opaque).takeUnretainedValue().handler(seconds)
}

/// 兜底转码：把 AVFoundation 解不了的编码解码后重新编码为 H.264 + AAC。
/// 按固定时长切成独立的小 MP4，转好一段就能播一段。
enum FfmpegTranscode {

    /// 只转前 2 分钟，避免长时间占用 CPU 和临时空间。
    static let maxSeconds: Double = 120

    /// 每个分片的时长（秒）。
    static let segmentSeconds: Double = 2.0

    struct Failure: Error {
        let message: String
    }

    /// 用 libavformat 读取视频总时长；读不到返回 0。
    /// AVFoundation 对 MKV / WebM / AVI 常常给不出 duration。
    static func probeDuration(of url: URL) -> Double {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return 0 }
            return lk_probe_duration_seconds(path)
        }
    }

    /// 把源文件从 `start` 开始、时长 `duration` 的一段转成独立 MP4。
    /// - Parameter onProgress: 已处理的源时间（秒），在后台线程调用。
    static func makeSegment(
        of url: URL,
        in directory: URL,
        start: Double,
        duration: Double,
        onProgress: ((Double) -> Void)? = nil
    ) throws -> URL {
        let output = directory
            .appendingPathComponent(String(format: "seg-%08.2f", start))
            .appendingPathExtension("mp4")

        let box = onProgress.map(TranscodeProgressBox.init)
        let opaque = box.map { Unmanaged.passUnretained($0).toOpaque() }

        var callback: (@convention(c) (Double, UnsafeMutableRawPointer?) -> Void)?
        if box != nil {
            callback = lookkitTranscodeProgress
        }

        var errorPointer: UnsafeMutablePointer<CChar>?
        let status: Int32 = url.withUnsafeFileSystemRepresentation { inputPath in
            guard let inputPath else { return -1 }
            return output.withUnsafeFileSystemRepresentation { outputPath in
                guard let outputPath else { return -1 }
                return lk_transcode_segment_to_mp4(
                    inputPath,
                    outputPath,
                    start,
                    duration,
                    callback,
                    opaque,
                    &errorPointer
                )
            }
        }

        defer {
            if let errorPointer {
                lk_transcode_free_error(errorPointer)
            }
        }

        if status != 0 {
            let message = errorPointer.map { String(cString: $0) } ?? "转码失败（\(status)）"
            try? FileManager.default.removeItem(at: output)
            throw Failure(message: message)
        }

        return output
    }
}
