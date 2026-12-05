import XCTest
@testable import ChiTieu

@MainActor
final class ZipArchiveTests: XCTestCase {

    func testCRC32KnownValue() {
        XCTAssertEqual(ZipArchive.crc32(Data("123456789".utf8)), 0xCBF4_3926)
    }

    func testCRC32Empty() {
        XCTAssertEqual(ZipArchive.crc32(Data()), 0)
    }

    func testRoundTripMultipleEntries() throws {
        var random = [UInt8](repeating: 0, count: 100 * 1024)
        for i in random.indices {
            random[i] = UInt8.random(in: 0...255)
        }
        let entries: [(name: String, data: Data)] = [
            (name: "data.json", data: Data("{\"chiTieu\":[1,2,3]}".utf8)),
            (name: "bills/hoá đơn.jpg", data: Data([0xFF, 0xD8, 0xFF, 0xE0, 0x01, 0x02, 0x03])),
            (name: "empty.txt", data: Data()),
            (name: "random.bin", data: Data(random))
        ]

        let zip = ZipArchive.create(entries: entries)
        let extracted = try ZipArchive.extract(zip)

        XCTAssertEqual(extracted.count, entries.count)
        for entry in entries {
            XCTAssertEqual(extracted[entry.name], entry.data, "Mismatch for \(entry.name)")
        }
        XCTAssertNotNil(extracted["bills/hoá đơn.jpg"])
        XCTAssertEqual(extracted["empty.txt"], Data())
    }

    func testRoundTripEmptyArchive() throws {
        let zip = ZipArchive.create(entries: [])
        let extracted = try ZipArchive.extract(zip)
        XCTAssertTrue(extracted.isEmpty)
    }

    func testExtractFromSlicedDataWithNonZeroStartIndex() throws {
        let zip = ZipArchive.create(entries: [(name: "a.txt", data: Data("hello".utf8))])
        let padded = Data([0x00, 0x01, 0x02]) + zip
        let sliced = padded[padded.startIndex.advanced(by: 3)...]
        XCTAssertNotEqual(sliced.startIndex, 0)
        let extracted = try ZipArchive.extract(sliced)
        XCTAssertEqual(extracted["a.txt"], Data("hello".utf8))
    }

    func testExtractEmptyDataThrows() {
        XCTAssertThrowsError(try ZipArchive.extract(Data()))
    }

    func testExtractGarbageThrows() {
        var garbage = [UInt8](repeating: 0, count: 1000)
        for i in garbage.indices {
            garbage[i] = UInt8(truncatingIfNeeded: i % 251)
        }
        XCTAssertThrowsError(try ZipArchive.extract(Data(garbage)))
    }

    func testExtractTruncatedThrows() {
        let zip = ZipArchive.create(entries: [
            (name: "a.txt", data: Data("hello world".utf8)),
            (name: "b.txt", data: Data(repeating: 7, count: 500))
        ])
        XCTAssertThrowsError(try ZipArchive.extract(zip.prefix(zip.count - 10)))
        XCTAssertThrowsError(try ZipArchive.extract(zip.prefix(zip.count / 2)))
        XCTAssertThrowsError(try ZipArchive.extract(zip.prefix(10)))
    }

    func testExtractCorruptedOffsetsThrows() {
        var bytes = [UInt8](ZipArchive.create(entries: [(name: "a.txt", data: Data("hello".utf8))]))
        // End of central directory is the last 22 bytes; corrupt the central directory offset.
        let eocd = bytes.count - 22
        bytes[eocd + 16] = 0xFF
        bytes[eocd + 17] = 0xFF
        bytes[eocd + 18] = 0xFF
        bytes[eocd + 19] = 0x7F
        XCTAssertThrowsError(try ZipArchive.extract(Data(bytes))) { error in
            XCTAssertEqual(error as? ZipArchive.ZipError, .invalidArchive)
        }
    }

    func testCorruptedDataThrowsCRCMismatch() {
        var bytes = [UInt8](ZipArchive.create(entries: [(name: "a.txt", data: Data("hello".utf8))]))
        // Local header (30) + name (5) -> data starts at offset 35.
        bytes[35] ^= 0xFF
        XCTAssertThrowsError(try ZipArchive.extract(Data(bytes))) { error in
            XCTAssertEqual(error as? ZipArchive.ZipError, .crcMismatch)
        }
    }

    func testUnsupportedCompressionThrows() {
        var bytes = [UInt8](ZipArchive.create(entries: [(name: "a.txt", data: Data("hello".utf8))]))
        // Central directory starts after local header (30) + name (5) + data (5) = 40.
        // Compression method is at offset 10 within the central header.
        bytes[40 + 10] = 8 // DEFLATE
        XCTAssertThrowsError(try ZipArchive.extract(Data(bytes))) { error in
            XCTAssertEqual(error as? ZipArchive.ZipError, .unsupportedCompression)
        }
    }
}
