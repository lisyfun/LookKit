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

/// 兜底转码：把 AVFoundation 解不了的编码解码后重新编码为 H.264 + AAC 的 MP4。
enum FfmpegTranscode {

    /// 只转前 2 分钟，保证预览能尽快出来，也避免长时间占用 CPU。
    static let maxSeconds: Double = 120

    struct Failure: Error {
        let message: String
    }

    /// - Parameter onProgress: 已转码到的源时间（秒），在后台线程调用。
    static func makePlayableCopy(
        of url: URL,
        in directory: URL,
        onProgress: ((Double) -> Void)? = nil
    ) throws -> URL {
        let output = directory
            .appendingPathComponent(UUID().uuidString)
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
                return lk_transcode_to_mp4(
                    inputPath,
                    outputPath,
                    maxSeconds,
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
