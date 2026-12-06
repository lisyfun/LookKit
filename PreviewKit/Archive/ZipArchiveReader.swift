import Foundation

/// 只读 ZIP 中央目录，不解压数据，所以列表几乎瞬时完成。
enum ZipArchiveReader {

    static func entries(in data: Data) throws -> [ArchiveEntry] {
        guard let eocd = findEndOfCentralDirectory(data) else {
            throw PreviewError.unreadable("zip")
        }

        var count = Int(ArchiveBytes.u16(data, eocd + 10) ?? 0)
        var directorySize = Int(ArchiveBytes.u32(data, eocd + 12) ?? 0)
        var directoryOffset = Int(ArchiveBytes.u32(data, eocd + 16) ?? 0)

        // ZIP64
        if count == 0xFFFF || directorySize == 0xFFFFFFFF || directoryOffset == 0xFFFFFFFF {
            if let locatorOffset = zip64LocatorOffset(data, eocd: eocd),
               ArchiveBytes.u32(data, locatorOffset) == 0x07064B50,
               let zip64Offset = ArchiveBytes.u64(data, locatorOffset + 8) {
                let offset = Int(zip64Offset)
                if ArchiveBytes.u32(data, offset) == 0x06064B50 {
                    count = Int(ArchiveBytes.u64(data, offset + 32) ?? 0)
                    directorySize = Int(ArchiveBytes.u64(data, offset + 40) ?? 0)
                    directoryOffset = Int(ArchiveBytes.u64(data, offset + 48) ?? 0)
                }
            }
        }

        let limit = min(count, ArchiveReader.maxEntries)
        var entries: [ArchiveEntry] = []
        entries.reserveCapacity(limit)
        var offset = directoryOffset

        for _ in 0..<limit {
            guard ArchiveBytes.u32(data, offset) == 0x02014B50 else { break }
            guard let flags = ArchiveBytes.u16(data, offset + 8),
                  let compressed32 = ArchiveBytes.u32(data, offset + 20),
                  let uncompressed32 = ArchiveBytes.u32(data, offset + 24),
                  let nameLength = ArchiveBytes.u16(data, offset + 28),
                  let extraLength = ArchiveBytes.u16(data, offset + 30),
                  let commentLength = ArchiveBytes.u16(data, offset + 32),
                  let dosTime = ArchiveBytes.u16(data, offset + 12),
                  let dosDate = ArchiveBytes.u16(data, offset + 14)
            else { break }

            let nameStart = offset + 46
            let nameEnd = nameStart + Int(nameLength)
            guard nameEnd <= data.count else { break }

            var uncompressed = Int64(uncompressed32)
            var compressed = Int64(compressed32)

            if uncompressed32 == 0xFFFFFFFF || compressed32 == 0xFFFFFFFF {
                let extraStart = nameEnd
                let extraEnd = min(extraStart + Int(extraLength), data.count)
                var cursor = extraStart
                while cursor + 4 <= extraEnd {
                    guard let fieldID = ArchiveBytes.u16(data, cursor),
                          let fieldLength = ArchiveBytes.u16(data, cursor + 2)
                    else { break }
                    if fieldID == 0x0001 {
                        var value = cursor + 4
                        let valueEnd = min(value + Int(fieldLength), extraEnd)
                        if uncompressed32 == 0xFFFFFFFF, value + 8 <= valueEnd {
                            uncompressed = Int64(ArchiveBytes.u64(data, value) ?? 0)
                            value += 8
                        }
                        if compressed32 == 0xFFFFFFFF, value + 8 <= valueEnd {
                            compressed = Int64(ArchiveBytes.u64(data, value) ?? 0)
                        }
                        break
                    }
                    cursor += 4 + Int(fieldLength)
                }
            }

            let rawName = data[nameStart..<nameEnd]
            let name = decodeName(rawName, isUTF8: flags & 0x800 != 0)
            let isDirectory = name.hasSuffix("/")

            entries.append(
                ArchiveEntry(
                    path: name,
                    kind: isDirectory ? .directory : .file,
                    uncompressedSize: isDirectory ? 0 : max(0, uncompressed),
                    compressedSize: isDirectory ? nil : max(0, compressed),
                    modified: makeDate(dosDate, time: dosTime)
                )
            )

            offset = nameEnd + Int(extraLength) + Int(commentLength)
        }

        return entries
    }

    // MARK: - EOCD

    private static func findEndOfCentralDirectory(_ data: Data) -> Int? {
        let minimumSize = 22
        guard data.count >= minimumSize else { return nil }
        let lowerBound = max(0, data.count - 65_557)
        var offset = data.count - minimumSize
        while offset >= lowerBound {
            if ArchiveBytes.u32(data, offset) == 0x06054B50 {
                return offset
            }
            offset -= 1
        }
        return nil
    }

    private static func zip64LocatorOffset(_ data: Data, eocd: Int) -> Int? {
        let offset = eocd - 20
        guard offset >= 0 else { return nil }
        return offset
    }

    // MARK: - Fields

    private static func decodeName(_ data: Data.SubSequence, isUTF8: Bool) -> String {
        let bytes = Data(data)
        let decoded: String
        if isUTF8, let value = String(data: bytes, encoding: .utf8) {
            decoded = value
        } else if let value = String(data: bytes, encoding: .utf8) {
            decoded = value
        } else if let value = String(data: bytes, encoding: .isoLatin1) {
            decoded = value
        } else {
            decoded = String(decoding: bytes, as: UTF8.self)
        }
        return ArchiveBytes.sanitize(decoded)
    }

    private static func makeDate(_ date: UInt16, time: UInt16) -> Date? {
        var components = DateComponents()
        components.year = 1980 + Int((date >> 9) & 0x7F)
        components.month = Int((date >> 5) & 0x0F)
        components.day = Int(date & 0x1F)
        components.hour = Int((time >> 11) & 0x1F)
        components.minute = Int((time >> 5) & 0x3F)
        components.second = Int(time & 0x1F) * 2
        guard let year = components.year, year >= 1980 else { return nil }
        return Calendar(identifier: .gregorian).date(from: components)
    }
}
