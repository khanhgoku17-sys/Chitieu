import Foundation

/// Tạo chuỗi VietQR (chuẩn EMVCo / NAPAS 247) ngay trên máy.
enum VietQR {
    static let napasGUID = "A000000727"
    static let serviceToAccount = "QRIBFTTA"
    static let maxMessageLength = 25

    /// Trả nil nếu BIN, số tài khoản hoặc số tiền không hợp lệ.
    static func payload(bin: String, accountNumber: String, amount: Int?, message: String = "") -> String? {
        guard bin.count == 6, bin.allSatisfy(\.isASCIIDigit) else { return nil }
        let account = accountNumber.filter { !$0.isWhitespace }
        guard !account.isEmpty, account.count <= 19,
              account.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        if let amount, amount <= 0 { return nil }

        let beneficiary = field("00", bin) + field("01", account)
        let merchant = field("00", napasGUID) + field("01", beneficiary) + field("02", serviceToAccount)

        var s = field("00", "01")
        s += field("01", amount == nil ? "11" : "12")
        s += field("38", merchant)
        s += field("53", "704")
        if let amount { s += field("54", String(amount)) }
        s += field("58", "VN")
        let text = sanitize(message)
        if !text.isEmpty { s += field("62", field("08", text)) }
        s += "6304"
        return s + crcHex(s)
    }

    /// Một trường TLV: id (2) + độ dài (2 chữ số) + giá trị. Giá trị phải là ASCII.
    static func field(_ id: String, _ value: String) -> String {
        let n = value.utf8.count
        return id + (n < 10 ? "0\(n)" : "\(n)") + value
    }

    /// CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF).
    static func crc16(_ text: String) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in text.utf8 {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                crc = (crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1
            }
        }
        return crc
    }

    static func crcHex(_ text: String) -> String {
        let hex = String(crc16(text), radix: 16, uppercase: true)
        return String(repeating: "0", count: 4 - hex.count) + hex
    }

    /// Nội dung chuyển khoản: bỏ dấu tiếng Việt, chỉ giữ ký tự an toàn, tối đa 25 ký tự.
    static func sanitize(_ message: String) -> String {
        let replaced = message
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
        let folded = replaced.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let allowed = folded.filter { $0.isASCII && ($0.isLetter || $0.isNumber || " .,-".contains($0)) }
        return String(allowed.prefix(maxMessageLength)).trimmingCharacters(in: .whitespaces)
    }
}
