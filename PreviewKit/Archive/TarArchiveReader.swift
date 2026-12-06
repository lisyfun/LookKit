import Foundation

/// 支持 ustar / GNU tar 的基本条目扫描。
enum TarArchiveReader {

    static func looksLikeTar(_ data: Data) -> Bool {
        guard data.count >= 512 else { return false }
        if hasUstarMagic(data) { return true }
        return checksumMatches(data, block: 0)
    }

    static func entries(in data: Data) throws -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        entries.reserveCapacity(256)

        var offset = 0
        var pendingLongName: String?

        while offset + 512 <= data.count, entries.count < ArchiveReader.maxEntries {
            let header = offset
            if isZeroBlock(data, at: header) { break }

            let name = ArchiveBytes.cString(data, header..<(header + 100))
            let prefix = ArchiveBytes.cString(data, (header + 345)..<(header + 500))
            let size = tarNumber(data, (header + 124)..<(header + 136))
            let modified = tarNumber(data, (header + 136)..<(header + 148))
            let type = data[header + 156]

            offset = header + 512
            let dataSize = Int(max(0, size))
            let paddedSize = ((dataSize + 511) / 512) * 512

            switch type {
            case 0x4C: // 'L' GNU long name
                if offset + dataSize <= data.count {
                    pendingLongName = ArchiveBytes.cString(data, offset..<(offset + dataSize))
                }

            case 0x4B: // 'K' GNU long link
                break

            case 0x78, 0x67: // pax extended headers
                break

            default:
                var path = name
                if let longName = pendingLongName {
                    path = longName
                    pendingLongName = nil
                } else if !prefix.isEmpty {
                    path = prefix + "/" + name
                }

                if !path.isEmpty {
                    let isDirectory = type == 0x35 || path.hasSuffix("/")
                    let kind: ArchiveEntry.Kind
                    if isDirectory {
                        kind = .directory
                    } else if type == 0x32 {
                        kind = .symlink
                    } else {
                        kind = .file
                    }

                    entries.append(
                        ArchiveEntry(
                            path: ArchiveBytes.sanitize(path),
                            kind: kind,
                            uncompressedSize: isDirectory ? 0 : max(0, size),
                            compressedSize: nil,
                            modified: modified > 0
                                ? Date(timeIntervalSince1970: TimeInterval(modified))
                                : nil
                        )
                    )
                }
            }

            offset += paddedSize
        }

        return entries
    }

    // MARK: - Detection

    private static func hasUstarMagic(_ data: Data) -> Bool {
        guard data.count >= 263 else { return false }
        return data[257] == 0x75
            && data[258] == 0x73
            && data[259] == 0x74
            && data[260] == 0x61
            && data[261] == 0x72
    }

    private static func checksumMatches(_ data: Data, block: Int) -> Bool {
        guard block + 512 <= data.count else { return false }
        let stored = tarNumber(data, (block + 148)..<(block + 156))
        guard stored > 0 else { return false }

        var sum = 0
        for index in 0..<512 {
            let byte = data[block + index]
            sum += (index >= 148 && index < 156) ? 32 : Int(byte)
        }
        return Int(stored) == sum
    }

    private static func isZeroBlock(_ data: Data, at offset: Int) -> Bool {
        guard offset + 512 <= data.count else { return true }
        for index in 0..<512 where data[offset + index] != 0 {
            return false
        }
        return true
    }

    private static func tarNumber(_ data: Data, _ range: Range<Int>) -> Int64 {
        guard range.lowerBound >= 0, range.upperBound <= data.count else { return 0 }
        let first = data[range.lowerBound]

        // GNU base-256 encoding
        if first & 0x80 != 0 {
            var value = Int64(first & 0x7F)
            for index in (range.lowerBound + 1)..<range.upperBound {
                value = (value << 8) | Int64(data[index])
            }
            return value
        }

        var value: Int64 = 0
        var sawDigit = false
        for index in range {
            let byte = data[index]
            if byte == 0 || byte == 32 {
                if sawDigit { break }
                continue
            }
            guard byte >= 48, byte <= 55 else { break }
            sawDigit = true
            value = value * 8 + Int64(byte - 48)
        }
        return value
    }
}
