import Foundation
import CryptoKit
import CommonCrypto
import Security

/// Password-based encryption for backup files.
///
/// Layout: magic(4) | version(1) | salt(16) | iterations UInt32 BE(4) | AES-GCM combined (nonce 12 + ciphertext + tag 16)
enum BackupCrypto {
    enum CryptoError: Error, LocalizedError, Equatable {
        case invalidFormat
        case unsupportedVersion
        case wrongPasswordOrCorrupted
        case keyDerivationFailed
        case randomFailed

        var errorDescription: String? {
            switch self {
            case .invalidFormat:
                return "File sao lưu không hợp lệ"
            case .unsupportedVersion:
                return "Phiên bản file sao lưu không hỗ trợ"
            case .wrongPasswordOrCorrupted:
                return "Sai mật khẩu hoặc file hỏng"
            case .keyDerivationFailed:
                return "Không tạo được khoá mã hoá từ mật khẩu"
            case .randomFailed:
                return "Không tạo được dữ liệu ngẫu nhiên"
            }
        }
    }

    static let magic: [UInt8] = Array("CTBK".utf8)
    static let formatVersion: UInt8 = 1
    static let defaultIterations: UInt32 = 210_000
    static let minIterations: UInt32 = 10_000
    static let maxIterations: UInt32 = 10_000_000
    static let saltLength: Int = 16
    static let keyLength: Int = 32

    /// magic(4) + version(1) + salt(16) + iterations(4)
    static let headerLength: Int = 4 + 1 + 16 + 4
    private static let nonceLength: Int = 12
    private static let tagLength: Int = 16

    // MARK: - Key derivation

    static func deriveKey(password: String, salt: Data, iterations: UInt32) throws -> SymmetricKey {
        let passwordChars: [CChar] = Array(password.utf8CString) // includes trailing NUL
        let passwordLength: Int = password.utf8.count
        let saltBytes: [UInt8] = [UInt8](salt)
        var derived = [UInt8](repeating: 0, count: keyLength)

        let status: Int32 = derived.withUnsafeMutableBufferPointer { (outBuffer: inout UnsafeMutableBufferPointer<UInt8>) -> Int32 in
            passwordChars.withUnsafeBufferPointer { (pwBuffer: UnsafeBufferPointer<CChar>) -> Int32 in
                saltBytes.withUnsafeBufferPointer { (saltBuffer: UnsafeBufferPointer<UInt8>) -> Int32 in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        pwBuffer.baseAddress,
                        passwordLength,
                        saltBuffer.baseAddress,
                        saltBuffer.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        iterations,
                        outBuffer.baseAddress,
                        outBuffer.count
                    )
                }
            }
        }

        guard status == Int32(kCCSuccess) else {
            throw CryptoError.keyDerivationFailed
        }
        let key = SymmetricKey(data: Data(derived))
        for i in derived.indices { derived[i] = 0 }
        return key
    }

    // MARK: - Encrypt

    static func encrypt(_ plaintext: Data, password: String, iterations: UInt32 = defaultIterations) throws -> Data {
        guard iterations >= minIterations, iterations <= maxIterations else {
            throw CryptoError.keyDerivationFailed
        }
        let salt = try randomBytes(saltLength)
        let key = try deriveKey(password: password, salt: salt, iterations: iterations)

        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else {
            throw CryptoError.invalidFormat
        }

        var output = Data()
        output.reserveCapacity(headerLength + combined.count)
        output.append(contentsOf: magic)
        output.append(contentsOf: [formatVersion])
        output.append(salt)
        output.append(contentsOf: bigEndianBytes(iterations))
        output.append(combined)
        return output
    }

    // MARK: - Decrypt

    static func decrypt(_ fileData: Data, password: String) throws -> Data {
        let bytes = [UInt8](fileData)
        guard bytes.count >= headerLength + nonceLength + tagLength else {
            throw CryptoError.invalidFormat
        }
        guard Array(bytes[0..<4]) == magic else {
            throw CryptoError.invalidFormat
        }
        guard bytes[4] == formatVersion else {
            throw CryptoError.unsupportedVersion
        }

        let salt = Data(bytes[5..<21])
        let b0 = UInt32(bytes[21]) << 24
        let b1 = UInt32(bytes[22]) << 16
        let b2 = UInt32(bytes[23]) << 8
        let b3 = UInt32(bytes[24])
        let iterations: UInt32 = b0 | b1 | b2 | b3
        guard iterations >= minIterations, iterations <= maxIterations else {
            throw CryptoError.invalidFormat
        }

        let combined = Data(bytes[headerLength..<bytes.count])
        let box: AES.GCM.SealedBox
        do {
            box = try AES.GCM.SealedBox(combined: combined)
        } catch {
            throw CryptoError.invalidFormat
        }

        let key = try deriveKey(password: password, salt: salt, iterations: iterations)
        do {
            return try AES.GCM.open(box, using: key)
        } catch {
            throw CryptoError.wrongPasswordOrCorrupted
        }
    }

    // MARK: - Helpers

    private static func randomBytes(_ count: Int) throws -> Data {
        var buffer = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &buffer)
        guard status == errSecSuccess else {
            throw CryptoError.randomFailed
        }
        return Data(buffer)
    }

    private static func bigEndianBytes(_ value: UInt32) -> [UInt8] {
        return [
            UInt8(truncatingIfNeeded: value >> 24),
            UInt8(truncatingIfNeeded: value >> 16),
            UInt8(truncatingIfNeeded: value >> 8),
            UInt8(truncatingIfNeeded: value)
        ]
    }
}
