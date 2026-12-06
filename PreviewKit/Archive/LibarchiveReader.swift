import Foundation

/// 系统 libarchive 的 Swift 封装，用来读取 ZIP/TAR 之外的格式。
enum LibarchiveReader {

    /// 无法识别或读取失败时返回 nil，交给上层提示不支持。
    static func entries(url: URL, maxEntries: Int) -> [ArchiveEntry]? {
        var list: UnsafeMutablePointer<lk_archive_entry>?
        var count: Int = 0

        let status: Int32 = url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return -1 }
            return lk_archive_list(path, &list, &count, Int32(clamping: maxEntries))
        }

        guard status == 0, let list else { return nil }
        defer { lk_archive_list_free(list, count) }

        var entries: [ArchiveEntry] = []
        entries.reserveCapacity(count)

        for index in 0..<count {
            let item = list[index]
            guard let rawPath = item.path else { continue }

            let kind: ArchiveEntry.Kind
            switch item.kind {
            case 1: kind = .directory
            case 2: kind = .symlink
            default: kind = .file
            }

            entries.append(
                ArchiveEntry(
                    path: ArchiveBytes.sanitize(String(cString: rawPath)),
                    kind: kind,
                    uncompressedSize: item.size,
                    compressedSize: nil,
                    modified: item.mtime > 0
                        ? Date(timeIntervalSince1970: TimeInterval(item.mtime))
                        : nil
                )
            )
        }

        return entries
    }

    static func formatName(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "7z": return "7Z"
        case "rar": return "RAR"
        case "xz": return "XZ"
        case "bz2", "bz": return "BZ2"
        case "zst", "zstd": return "ZSTD"
        case "iso": return "ISO"
        case "cpio": return "CPIO"
        case "lzma": return "LZMA"
        case "lz4": return "LZ4"
        default: return "ARCHIVE"
        }
    }
}
