import Foundation

/// Định dạng tiền VND: số nguyên, dấu chấm phân cách hàng nghìn.
enum Money {
    /// 1234567 -> "1.234.567"
    static func grouped(_ value: Int) -> String {
        let magnitude = value.magnitude
        var digits = Array(String(magnitude))
        var out: [Character] = []
        out.reserveCapacity(digits.count + digits.count / 3)
        var count = 0
        while let ch = digits.popLast() {
            if count > 0 && count % 3 == 0 { out.append(".") }
            out.append(ch)
            count += 1
        }
        let body = String(out.reversed())
        return value < 0 ? "-" + body : body
    }

    /// "1.234.567 đ"; signed = true thêm "+" cho số dương.
    static func format(_ value: Int, signed: Bool = false) -> String {
        if signed && value > 0 { return "+" + grouped(value) + " đ" }
        if value < 0 { return "−" + grouped(-value) + " đ" }
        return grouped(value) + " đ"
    }

    /// Đọc số tiền từ chuỗi người dùng/ngân hàng: bỏ mọi ký tự không phải số.
    /// "173,227" / "173.227" / "173 227đ" -> 173227. Trả nil nếu không có chữ số.
    static func parseDigits(_ text: String) -> Int? {
        let digits = text.filter(\.isASCIIDigit)
        guard !digits.isEmpty, digits.count <= 15 else { return nil }
        return Int(digits)
    }
}

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
