import Foundation

/// 兜底转码：把 AVFoundation 解不了的编码解码后重新编码为 H.264 + AAC 的 MP4。
enum FfmpegTranscode {

    /// 只转前 2 分钟，保证预览能尽快出来，也避免长时间占用 CPU。
    static let maxSeconds: Double = 120

    struct Failure: Error {
        let message: String
    }

    static func makePlayableCopy(of url: URL, in directory: URL) throws -> URL {
        let output = directory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")

        var errorPointer: UnsafeMutablePointer<CChar>?
        let status: Int32 = url.withUnsafeFileSystemRepresentation { inputPath in
            guard let inputPath else { return -1 }
            return output.withUnsafeFileSystemRepresentation { outputPath in
                guard let outputPath else { return -1 }
                return lk_transcode_to_mp4(inputPath, outputPath, maxSeconds, &errorPointer)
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
