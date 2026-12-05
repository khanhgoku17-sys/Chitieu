import XCTest
@testable import ChiTieu

@MainActor
final class BackupCryptoTests: XCTestCase {

    private static let fastIterations: UInt32 = 10_000
    private static let password = "Mật khẩu 123!"

    private func assertCryptoError(
        _ expected: BackupCrypto.CryptoError,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ body: () throws -> Void
    ) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? BackupCrypto.CryptoError, expected, file: file, line: line)
        }
    }

    func testRoundTrip() throws {
        let plain = Data("Xin chào, chi tiêu tháng 12: 150.000đ".utf8)
        let encrypted = try BackupCrypto.encrypt(plain, password: Self.password, iterations: Self.fastIterations)
        let decrypted = try BackupCrypto.decrypt(encrypted, password: Self.password)
        XCTAssertEqual(decrypted, plain)
    }

    func testRoundTripEmptyPlaintext() throws {
        let encrypted = try BackupCrypto.encrypt(Data(), password: Self.password, iterations: Self.fastIterations)
        let decrypted = try BackupCrypto.decrypt(encrypted, password: Self.password)
        XCTAssertEqual(decrypted, Data())
    }

    func testRoundTripLargeData() throws {
        var raw = [UInt8](repeating: 0, count: 256 * 1024)
        for i in raw.indices {
            raw[i] = UInt8.random(in: 0...255)
        }
        let plain = Data(raw)
        let encrypted = try BackupCrypto.encrypt(plain, password: Self.password, iterations: Self.fastIterations)
        XCTAssertEqual(try BackupCrypto.decrypt(encrypted, password: Self.password), plain)
    }

    func testRoundTripDefaultIterations() throws {
        let plain = Data("default iterations".utf8)
        let encrypted = try BackupCrypto.encrypt(plain, password: Self.password)
        let bytes = [UInt8](encrypted)
        let b0 = UInt32(bytes[21]) << 24
        let b1 = UInt32(bytes[22]) << 16
        let b2 = UInt32(bytes[23]) << 8
        let b3 = UInt32(bytes[24])
        let iterations: UInt32 = b0 | b1 | b2 | b3
        XCTAssertEqual(iterations, BackupCrypto.defaultIterations)
        XCTAssertEqual(try BackupCrypto.decrypt(encrypted, password: Self.password), plain)
    }

    func testWrongPasswordThrows() throws {
        let encrypted = try BackupCrypto.encrypt(Data("secret".utf8), password: Self.password, iterations: Self.fastIterations)
        assertCryptoError(.wrongPasswordOrCorrupted) {
            _ = try BackupCrypto.decrypt(encrypted, password: "sai mật khẩu")
        }
    }

    func testTamperedTagThrows() throws {
        let encrypted = try BackupCrypto.encrypt(Data("secret data".utf8), password: Self.password, iterations: Self.fastIterations)
        var bytes = [UInt8](encrypted)
        bytes[bytes.count - 1] ^= 0x01
        let tampered = Data(bytes)
        assertCryptoError(.wrongPasswordOrCorrupted) {
            _ = try BackupCrypto.decrypt(tampered, password: Self.password)
        }
    }

    func testTamperedCiphertextThrows() throws {
        let encrypted = try BackupCrypto.encrypt(Data("secret data".utf8), password: Self.password, iterations: Self.fastIterations)
        var bytes = [UInt8](encrypted)
        // header (25) + nonce (12) -> first ciphertext byte at 37
        bytes[37] ^= 0x80
        let tampered = Data(bytes)
        assertCryptoError(.wrongPasswordOrCorrupted) {
            _ = try BackupCrypto.decrypt(tampered, password: Self.password)
        }
    }

    func testBadMagicThrowsInvalidFormat() throws {
        let encrypted = try BackupCrypto.encrypt(Data("x".utf8), password: Self.password, iterations: Self.fastIterations)
        var bytes = [UInt8](encrypted)
        bytes[0] = UInt8(ascii: "X")
        let bad = Data(bytes)
        assertCryptoError(.invalidFormat) {
            _ = try BackupCrypto.decrypt(bad, password: Self.password)
        }
    }

    func testUnsupportedVersionThrows() throws {
        let encrypted = try BackupCrypto.encrypt(Data("x".utf8), password: Self.password, iterations: Self.fastIterations)
        var bytes = [UInt8](encrypted)
        bytes[4] = 99
        let bad = Data(bytes)
        assertCryptoError(.unsupportedVersion) {
            _ = try BackupCrypto.decrypt(bad, password: Self.password)
        }
    }

    func testIterationsOutOfRangeThrowsInvalidFormat() throws {
        let encrypted = try BackupCrypto.encrypt(Data("x".utf8), password: Self.password, iterations: Self.fastIterations)
        var low = [UInt8](encrypted)
        low[21] = 0; low[22] = 0; low[23] = 0; low[24] = 1
        let lowData = Data(low)
        assertCryptoError(.invalidFormat) {
            _ = try BackupCrypto.decrypt(lowData, password: Self.password)
        }

        var high = [UInt8](encrypted)
        high[21] = 0xFF; high[22] = 0xFF; high[23] = 0xFF; high[24] = 0xFF
        let highData = Data(high)
        assertCryptoError(.invalidFormat) {
            _ = try BackupCrypto.decrypt(highData, password: Self.password)
        }
    }

    func testTooShortThrowsInvalidFormat() {
        assertCryptoError(.invalidFormat) {
            _ = try BackupCrypto.decrypt(Data(), password: Self.password)
        }
        let shortData = Data(BackupCrypto.magic + [BackupCrypto.formatVersion, 0, 0, 0])
        assertCryptoError(.invalidFormat) {
            _ = try BackupCrypto.decrypt(shortData, password: Self.password)
        }
    }

    func testTwoEncryptionsDiffer() throws {
        let plain = Data("same data".utf8)
        let first = try BackupCrypto.encrypt(plain, password: Self.password, iterations: Self.fastIterations)
        let second = try BackupCrypto.encrypt(plain, password: Self.password, iterations: Self.fastIterations)
        XCTAssertNotEqual(first, second)
        // Salt must differ.
        XCTAssertNotEqual(Array([UInt8](first)[5..<21]), Array([UInt8](second)[5..<21]))
        XCTAssertEqual(try BackupCrypto.decrypt(first, password: Self.password), plain)
        XCTAssertEqual(try BackupCrypto.decrypt(second, password: Self.password), plain)
    }

    func testHeaderLayout() throws {
        let plain = Data("layout check".utf8)
        let iterations: UInt32 = 12_345
        let encrypted = try BackupCrypto.encrypt(plain, password: Self.password, iterations: iterations)
        let bytes = [UInt8](encrypted)

        XCTAssertEqual(Array(bytes[0..<4]), BackupCrypto.magic)
        XCTAssertEqual(Array(bytes[0..<4]), Array("CTBK".utf8))
        XCTAssertEqual(bytes[4], 1)
        XCTAssertEqual(bytes[4], BackupCrypto.formatVersion)

        let b0 = UInt32(bytes[21]) << 24
        let b1 = UInt32(bytes[22]) << 16
        let b2 = UInt32(bytes[23]) << 8
        let b3 = UInt32(bytes[24])
        XCTAssertEqual(b0 | b1 | b2 | b3, iterations)

        // magic 4 + version 1 + salt 16 + iterations 4 + nonce 12 + ciphertext + tag 16
        XCTAssertEqual(bytes.count, 4 + 1 + 16 + 4 + 12 + plain.count + 16)
    }

    func testDeriveKeyDeterministic() throws {
        let salt = Data(repeating: 0xAB, count: 16)
        let k1 = try BackupCrypto.deriveKey(password: "abc", salt: salt, iterations: Self.fastIterations)
        let k2 = try BackupCrypto.deriveKey(password: "abc", salt: salt, iterations: Self.fastIterations)
        let k3 = try BackupCrypto.deriveKey(password: "abd", salt: salt, iterations: Self.fastIterations)
        XCTAssertEqual(k1.bitCount, 256)
        let d1 = k1.withUnsafeBytes { Data($0) }
        let d2 = k2.withUnsafeBytes { Data($0) }
        let d3 = k3.withUnsafeBytes { Data($0) }
        XCTAssertEqual(d1, d2)
        XCTAssertNotEqual(d1, d3)
    }
}
