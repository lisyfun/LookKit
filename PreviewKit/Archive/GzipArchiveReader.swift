import Foundation

enum GzipArchiveReader {

    static let maxInputSize = 256 * 1024 * 1024

    struct HeaderInfo {
        let name: String?
        let modified: Date?
    }

    static func decompress(_ data: Data) throws -> Data {
        guard data.count <= maxInputSize else {
            throw PreviewError.fileTooLarge
        }

        var output: UnsafeMutablePointer<UInt8>?
        var outputLength = 0

        let status: Int32 = data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else {
                return -1
            }
            return lookkit_gzip_decompress(base, data.count, &output, &outputLength)
        }

        guard status == 0, let pointer = output else {
            throw PreviewError.unreadable("gzip (code \(status))")
        }
        defer { lookkit_gzip_free(pointer) }

        return Data(bytes: pointer, count: outputLength)
    }

    static func headerInfo(_ data: Data) -> HeaderInfo {
        guard data.count >= 10 else {
            return HeaderInfo(name: nil, modified: nil)
        }

        let flags = data[3]
        let mtime = UInt32(data[4])
            | (UInt32(data[5]) << 8)
            | (UInt32(data[6]) << 16)
            | (UInt32(data[7]) << 24)

        var offset = 10

        // FEXTRA
        if flags & 0x04 != 0 {
            guard offset + 2 <= data.count else {
                return HeaderInfo(name: nil, modified: nil)
            }
            let extraLength = Int(data[offset]) | (Int(data[offset + 1]) << 8)
            offset += 2 + extraLength
        }

        var nameBytes: [UInt8] = []
        // FNAME
        if flags & 0x08 != 0 {
            while offset < data.count, data[offset] != 0 {
                nameBytes.append(data[offset])
                offset += 1
            }
        }

        let name = nameBytes.isEmpty
            ? nil
            : ArchiveBytes.sanitize(String(decoding: nameBytes, as: UTF8.self))
        let modified = mtime > 0
            ? Date(timeIntervalSince1970: TimeInterval(mtime))
            : nil

        return HeaderInfo(name: name, modified: modified)
    }
}
