import Foundation

/// 用 libavformat 把不支持 AVFoundation 的容器重新封装成 MP4。
enum FfmpegRemux {

    /// 最多转封装 10 分钟，避免大文件占用过多临时空间。
    static let maxSeconds: Double = 600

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
                return lk_remux_to_mp4(inputPath, outputPath, maxSeconds, &errorPointer)
            }
        }

        defer {
            if let errorPointer {
                lk_remux_free_error(errorPointer)
            }
        }

        if status != 0 {
            let message = errorPointer.map { String(cString: $0) } ?? "转封装失败（\(status)）"
            try? FileManager.default.removeItem(at: output)
            throw Failure(message: message)
        }

        return output
    }
}
