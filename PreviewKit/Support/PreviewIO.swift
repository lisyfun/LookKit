import Foundation

/// 读取文件开头的一段内容，避免超大文件拖慢预览。
func readPreviewData(_ url: URL, limit: Int = 2 * 1024 * 1024) throws -> Data {
    let handle: FileHandle
    do {
        handle = try FileHandle(forReadingFrom: url)
    } catch {
        throw PreviewError.unreadable(url.lastPathComponent)
    }
    defer { try? handle.close() }

    return (try? handle.read(upToCount: limit)) ?? Data()
}

func decodeText(_ data: Data) -> String {
    if let text = String(data: data, encoding: .utf8) {
        return text
    }
    if let text = String(data: data, encoding: .isoLatin1) {
        return text
    }
    return String(decoding: data, as: UTF8.self)
}
