import Foundation

struct ArchiveEntry {
    enum Kind {
        case file
        case directory
        case symlink
    }

    let path: String
    let kind: Kind
    let uncompressedSize: Int64
    let compressedSize: Int64?
    let modified: Date?

    var isDirectory: Bool { kind == .directory }
}

enum ArchiveReader {

    static let maxEntries = 20_000

    struct Result {
        let format: String
        let entries: [ArchiveEntry]
        let truncated: Bool
    }

    static func read(url: URL) throws -> Result {
        let head = readPrefix(url, 512)
        guard head.count >= 4 else {
            throw PreviewError.unsupportedType(url.pathExtension)
        }

        // ZIP: local file header / empty archive / spanned marker
        if head[0] == 0x50, head[1] == 0x4B,
           head[2] == 0x03 || head[2] == 0x05 || head[2] == 0x07 {
            let data = try load(url)
            let entries = try ZipArchiveReader.entries(in: data)
            return Result(format: "ZIP", entries: entries, truncated: entries.count >= maxEntries)
        }

        // gzip：可能是 tar.gz、zip.gz，或单个压缩文件
        if head[0] == 0x1F, head[1] == 0x8B {
            let data = try load(url)
            let decompressed = try GzipArchiveReader.decompress(data)

            if TarArchiveReader.looksLikeTar(decompressed) {
                let entries = try TarArchiveReader.entries(in: decompressed)
                return Result(
                    format: "TAR.GZ",
                    entries: entries,
                    truncated: entries.count >= maxEntries
                )
            }

            if decompressed.count >= 4,
               decompressed[0] == 0x50, decompressed[1] == 0x4B,
               decompressed[2] == 0x03 || decompressed[2] == 0x05 || decompressed[2] == 0x07 {
                let entries = try ZipArchiveReader.entries(in: decompressed)
                return Result(
                    format: "ZIP.GZ",
                    entries: entries,
                    truncated: entries.count >= maxEntries
                )
            }

            let header = GzipArchiveReader.headerInfo(data)
            let fallbackName = url.deletingPathExtension().lastPathComponent
            let entry = ArchiveEntry(
                path: header.name ?? fallbackName,
                kind: .file,
                uncompressedSize: Int64(decompressed.count),
                compressedSize: Int64(data.count),
                modified: header.modified
            )
            return Result(format: "GZIP", entries: [entry], truncated: false)
        }

        if TarArchiveReader.looksLikeTar(head) {
            let data = try load(url)
            let entries = try TarArchiveReader.entries(in: data)
            return Result(format: "TAR", entries: entries, truncated: entries.count >= maxEntries)
        }

        // 其余格式（7z / RAR / xz / bzip2 / zstd / ISO 等）交给系统 libarchive。
        if let entries = LibarchiveReader.entries(url: url, maxEntries: maxEntries) {
            return Result(
                format: LibarchiveReader.formatName(for: url),
                entries: entries,
                truncated: entries.count >= maxEntries
            )
        }

        throw PreviewError.unsupportedType(url.pathExtension)
    }

    private static func load(_ url: URL) throws -> Data {
        do {
            return try Data(contentsOf: url, options: [.mappedIfSafe])
        } catch {
            throw PreviewError.unreadable(url.lastPathComponent)
        }
    }

    private static func readPrefix(_ url: URL, _ length: Int) -> Data {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return Data() }
        defer { try? handle.close() }
        return (try? handle.read(upToCount: length)) ?? Data()
    }
}

// MARK: - Binary helpers

enum ArchiveBytes {

    static func u16(_ data: Data, _ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= data.count else { return nil }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    static func u32(_ data: Data, _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= data.count else { return nil }
        var value: UInt32 = 0
        for index in 0..<4 {
            value |= UInt32(data[offset + index]) << (8 * index)
        }
        return value
    }

    static func u64(_ data: Data, _ offset: Int) -> UInt64? {
        guard offset >= 0, offset + 8 <= data.count else { return nil }
        var value: UInt64 = 0
        for index in 0..<8 {
            value |= UInt64(data[offset + index]) << (8 * index)
        }
        return value
    }

    static func cString(_ data: Data, _ range: Range<Int>) -> String {
        guard range.lowerBound >= 0, range.upperBound <= data.count else { return "" }
        let slice = data[range]
        let bytes = slice.prefix { $0 != 0 }
        return String(decoding: bytes, as: UTF8.self)
    }

    static func sanitize(_ name: String) -> String {
        name
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
    }
}
