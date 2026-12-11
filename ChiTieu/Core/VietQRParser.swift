import Foundation

extension VietQR {
    /// Thông tin đọc được từ một mã VietQR.
    struct Info: Equatable, Sendable {
        var bin: String
        var accountNumber: String
        var amount: Int?
        var message: String
        /// Tên người nhận, phần lớn mã QR không có.
        var name: String
    }

    /// Đọc chuỗi VietQR. Trả nil nếu không phải VietQR chuyển tới tài khoản hoặc sai CRC.
    static func parse(_ raw: String) -> Info? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 8 else { return nil }
        let body = String(text.dropLast(4))
        guard body.hasSuffix("6304"), crcHex(body) == text.suffix(4).uppercased() else { return nil }
        guard let top = tlv(text),
              let merchantText = top["38"], let merchant = tlv(merchantText),
              merchant["00"] == napasGUID,
              let beneficiaryText = merchant["01"], let beneficiary = tlv(beneficiaryText),
              let bin = beneficiary["00"], bin.count == 6, bin.allSatisfy(\.isASCIIDigit),
              let account = beneficiary["01"], !account.isEmpty else { return nil }
        let amount = top["54"].flatMap { Int($0.prefix { $0.isASCIIDigit }) }
        let message = top["62"].flatMap { tlv($0)?["08"] } ?? ""
        return Info(bin: bin, accountNumber: account,
                    amount: (amount ?? 0) > 0 ? amount : nil,
                    message: message, name: top["59"] ?? "")
    }

    /// Tách chuỗi TLV thành [id: giá trị]. Trả nil nếu độ dài sai.
    static func tlv(_ text: String) -> [String: String]? {
        let chars = Array(text)
        var result: [String: String] = [:]
        var i = 0
        while i < chars.count {
            guard i + 4 <= chars.count, let n = Int(String(chars[(i + 2)..<(i + 4)])), n >= 0,
                  i + 4 + n <= chars.count else { return nil }
            result[String(chars[i..<(i + 2)])] = String(chars[(i + 4)..<(i + 4 + n)])
            i += 4 + n
        }
        return result
    }
}
