import Foundation

/// Minimal ZIP reader/writer (STORE method only, no ZIP64).
enum ZipArchive {
    enum ZipError: Error, Equatable {
        case invalidArchive
        case unsupportedCompression
        case crcMismatch
    }

    // MARK: - Signatures

    private static let localHeaderSignature: UInt32 = 0x0403_4b50
    private static let centralHeaderSignature: UInt32 = 0x0201_4b50
    private static let endOfCentralDirSignature: UInt32 = 0x0605_4b50

    private static let localHeaderSize = 30
    private static let centralHeaderSize = 46
    private static let endOfCentralDirSize = 22

    /// General purpose bit 11: filename and comment are UTF-8.
    private static let utf8Flag: UInt16 = 0x0800
    /// DOS time 00:00:00.
    private static let dosTime: UInt16 = 0
    /// DOS date 1980-01-01 (year offset 0, month 1, day 1).
    private static let dosDate: UInt16 = 0x0021

    // MARK: - CRC32

    private static let table: [UInt32] = {
        var result = [UInt32](repeating: 0, count: 256)
        for i in 0..<256 {
            var c = UInt32(i)
            for _ in 0..<8 {
                if c & 1 != 0 {
                    c = 0xEDB8_8320 ^ (c >> 1)
                } else {
                    c = c >> 1
                }
            }
            result[i] = c
        }
        return result
    }()

    static func crc32(_ data: Data) -> UInt32 {
        let tbl = table
        var crc: UInt32 = 0xFFFF_FFFF
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for byte in buffer {
                let index = Int((crc ^ UInt32(byte)) & 0xFF)
                crc = tbl[index] ^ (crc >> 8)
            }
        }
        return crc ^ 0xFFFF_FFFF
    }

    // MARK: - Create

    static func create(entries: [(name: String, data: Data)]) -> Data {
        var output = [UInt8]()
        var central = [UInt8]()
        var entryCount = 0

        for entry in entries {
            var nameBytes = Array(entry.name.utf8)
            if nameBytes.count > 0xFFFF {
                nameBytes = Array(nameBytes.prefix(0xFFFF))
            }
            let nameLength = UInt16(truncatingIfNeeded: nameBytes.count)
            let checksum = crc32(entry.data)
            let size = UInt32(truncatingIfNeeded: entry.data.count)
            let localOffset = UInt32(truncatingIfNeeded: output.count)

            // Local file header
            appendUInt32(&output, localHeaderSignature)
            appendUInt16(&output, 20)          // version needed to extract
            appendUInt16(&output, utf8Flag)    // general purpose flags
            appendUInt16(&output, 0)           // compression method: STORE
            appendUInt16(&output, dosTime)
            appendUInt16(&output, dosDate)
            appendUInt32(&output, checksum)
            appendUInt32(&output, size)        // compressed size
            appendUInt32(&output, size)        // uncompressed size
            appendUInt16(&output, nameLength)
            appendUInt16(&output, 0)           // extra field length
            output.append(contentsOf: nameBytes)
            output.append(contentsOf: entry.data)

            // Central directory header
            appendUInt32(&central, centralHeaderSignature)
            appendUInt16(&central, 20)         // version made by
            appendUInt16(&central, 20)         // version needed to extract
            appendUInt16(&central, utf8Flag)
            appendUInt16(&central, 0)          // compression method
            appendUInt16(&central, dosTime)
            appendUInt16(&central, dosDate)
            appendUInt32(&central, checksum)
            appendUInt32(&central, size)
            appendUInt32(&central, size)
            appendUInt16(&central, nameLength)
            appendUInt16(&central, 0)          // extra field length
            appendUInt16(&central, 0)          // file comment length
            appendUInt16(&central, 0)          // disk number start
            appendUInt16(&central, 0)          // internal attributes
            appendUInt32(&central, 0)          // external attributes
            appendUInt32(&central, localOffset)
            central.append(contentsOf: nameBytes)

            entryCount += 1
        }

        let centralOffset = UInt32(truncatingIfNeeded: output.count)
        let centralSize = UInt32(truncatingIfNeeded: central.count)
        let count16 = UInt16(truncatingIfNeeded: entryCount)
        output.append(contentsOf: central)

        // End of central directory record
        appendUInt32(&output, endOfCentralDirSignature)
        appendUInt16(&output, 0)               // number of this disk
        appendUInt16(&output, 0)               // disk where central directory starts
        appendUInt16(&output, count16)         // entries on this disk
        appendUInt16(&output, count16)         // total entries
        appendUInt32(&output, centralSize)
        appendUInt32(&output, centralOffset)
        appendUInt16(&output, 0)               // comment length

        return Data(output)
    }

    // MARK: - Extract

    static func extract(_ data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        let total = bytes.count
        guard total >= endOfCentralDirSize else { throw ZipError.invalidArchive }

        // Find end of central directory (search backwards, comment up to 0xFFFF bytes).
        var eocd = -1
        let lowest = max(0, total - endOfCentralDirSize - 0xFFFF)
        var position = total - endOfCentralDirSize
        while position >= lowest {
            if readUInt32(bytes, position) == endOfCentralDirSignature {
                eocd = position
                break
            }
            position -= 1
        }
        guard eocd >= 0 else { throw ZipError.invalidArchive }

        guard let entryCount = readUInt16(bytes, eocd + 10),
              let centralSize = readUInt32(bytes, eocd + 12),
              let centralOffset = readUInt32(bytes, eocd + 16) else {
            throw ZipError.invalidArchive
        }

        let centralStart = Int(centralOffset)
        let centralEnd = centralStart + Int(centralSize)
        guard centralStart >= 0, centralEnd <= eocd, centralStart <= centralEnd else {
            throw ZipError.invalidArchive
        }

        var result: [String: Data] = [:]
        var cursor = centralStart

        for _ in 0..<Int(entryCount) {
            guard cursor + centralHeaderSize <= centralEnd,
                  readUInt32(bytes, cursor) == centralHeaderSignature,
                  let flags = readUInt16(bytes, cursor + 8),
                  let method = readUInt16(bytes, cursor + 10),
                  let checksum = readUInt32(bytes, cursor + 16),
                  let compressedSize = readUInt32(bytes, cursor + 20),
                  let uncompressedSize = readUInt32(bytes, cursor + 24),
                  let nameLength = readUInt16(bytes, cursor + 28),
                  let extraLength = readUInt16(bytes, cursor + 30),
                  let commentLength = readUInt16(bytes, cursor + 32),
                  let localOffset = readUInt32(bytes, cursor + 42) else {
                throw ZipError.invalidArchive
            }

            let nameStart = cursor + centralHeaderSize
            let nameEnd = nameStart + Int(nameLength)
            let nextCursor = nameEnd + Int(extraLength) + Int(commentLength)
            guard nameEnd <= centralEnd, nextCursor <= centralEnd else {
                throw ZipError.invalidArchive
            }
            let name = String(decoding: bytes[nameStart..<nameEnd], as: UTF8.self)

            // Bit 0 = encrypted: not supported.
            guard flags & 0x0001 == 0, method == 0 else {
                throw ZipError.unsupportedCompression
            }
            guard compressedSize == uncompressedSize else {
                throw ZipError.invalidArchive
            }

            // Local header
            let localStart = Int(localOffset)
            guard localStart + localHeaderSize <= total,
                  readUInt32(bytes, localStart) == localHeaderSignature,
                  let localNameLength = readUInt16(bytes, localStart + 26),
                  let localExtraLength = readUInt16(bytes, localStart + 28) else {
                throw ZipError.invalidArchive
            }

            let dataStart = localStart + localHeaderSize + Int(localNameLength) + Int(localExtraLength)
            let dataEnd = dataStart + Int(compressedSize)
            guard dataStart <= total, dataEnd <= total, dataStart <= dataEnd else {
                throw ZipError.invalidArchive
            }

            let fileData = Data(bytes[dataStart..<dataEnd])
            guard crc32(fileData) == checksum else {
                throw ZipError.crcMismatch
            }

            if !name.isEmpty && !name.hasSuffix("/") {
                result[name] = fileData
            }
            cursor = nextCursor
        }

        return result
    }

    // MARK: - Little-endian helpers

    private static func appendUInt16(_ buffer: inout [UInt8], _ value: UInt16) {
        buffer.append(UInt8(truncatingIfNeeded: value))
        buffer.append(UInt8(truncatingIfNeeded: value >> 8))
    }

    private static func appendUInt32(_ buffer: inout [UInt8], _ value: UInt32) {
        buffer.append(UInt8(truncatingIfNeeded: value))
        buffer.append(UInt8(truncatingIfNeeded: value >> 8))
        buffer.append(UInt8(truncatingIfNeeded: value >> 16))
        buffer.append(UInt8(truncatingIfNeeded: value >> 24))
    }

    private static func readUInt16(_ bytes: [UInt8], _ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= bytes.count else { return nil }
        let b0 = UInt16(bytes[offset])
        let b1 = UInt16(bytes[offset + 1])
        return b0 | (b1 << 8)
    }

    private static func readUInt32(_ bytes: [UInt8], _ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= bytes.count else { return nil }
        let b0 = UInt32(bytes[offset])
        let b1 = UInt32(bytes[offset + 1])
        let b2 = UInt32(bytes[offset + 2])
        let b3 = UInt32(bytes[offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}
