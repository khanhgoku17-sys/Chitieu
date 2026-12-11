import XCTest
@testable import ChiTieu

final class VietQRTests: XCTestCase {
    func testCRCStandardVector() {
        // Vector chuẩn của CRC-16/CCITT-FALSE
        XCTAssertEqual(VietQR.crc16("123456789"), 0x29B1)
        XCTAssertEqual(VietQR.crcHex("123456789"), "29B1")
    }

    /// Tách chuỗi TLV thành [id: value].
    private func parse(_ s: String) -> [String: String] {
        var result: [String: String] = [:]
        var rest = Substring(s)
        while rest.count >= 4 {
            let id = String(rest.prefix(2))
            rest = rest.dropFirst(2)
            guard let n = Int(rest.prefix(2)) else { break }
            rest = rest.dropFirst(2)
            result[id] = String(rest.prefix(n))
            rest = rest.dropFirst(n)
        }
        return result
    }

    func testPayloadStructure() throws {
        let s = try XCTUnwrap(VietQR.payload(bin: "970422", accountNumber: "0123456789",
                                             amount: 173_227, message: "Trả tiền ăn"))
        let top = parse(s)
        XCTAssertEqual(top["00"], "01")
        XCTAssertEqual(top["01"], "12")
        XCTAssertEqual(top["53"], "704")
        XCTAssertEqual(top["54"], "173227")
        XCTAssertEqual(top["58"], "VN")
        let merchant = parse(try XCTUnwrap(top["38"]))
        XCTAssertEqual(merchant["00"], "A000000727")
        XCTAssertEqual(merchant["02"], "QRIBFTTA")
        let beneficiary = parse(try XCTUnwrap(merchant["01"]))
        XCTAssertEqual(beneficiary["00"], "970422")
        XCTAssertEqual(beneficiary["01"], "0123456789")
        XCTAssertEqual(parse(try XCTUnwrap(top["62"]))["08"], "Tra tien an")
        // CRC tính trên toàn bộ chuỗi kể cả "6304"
        XCTAssertEqual(String(s.suffix(4)), VietQR.crcHex(String(s.dropLast(4))))
        XCTAssertEqual(String(s.dropLast(4).suffix(4)), "6304")
    }

    func testKnownPrefix() throws {
        let s = try XCTUnwrap(VietQR.payload(bin: "970403", accountNumber: "0011012345678", amount: nil))
        XCTAssertTrue(s.hasPrefix("00020101021138570010A00000072701270006970403011300110123456780208QRIBFTTA53037045802VN6304"))
    }

    func testParseRoundTrip() throws {
        let s = try XCTUnwrap(VietQR.payload(bin: "970422", accountNumber: "0123456789",
                                             amount: 50_000, message: "tien com"))
        XCTAssertEqual(VietQR.parse(s), VietQR.Info(bin: "970422", accountNumber: "0123456789",
                                                    amount: 50_000, message: "tien com", name: ""))
        let still = try XCTUnwrap(VietQR.payload(bin: "970436", accountNumber: "999", amount: nil))
        XCTAssertNil(try XCTUnwrap(VietQR.parse(still)).amount)
    }

    func testParseRejectsBadInput() throws {
        let s = try XCTUnwrap(VietQR.payload(bin: "970422", accountNumber: "0123456789", amount: 50_000))
        XCTAssertNil(VietQR.parse(s.replacingOccurrences(of: "50000", with: "90000")))  // sai CRC
        XCTAssertNil(VietQR.parse("https://example.com/abcdef"))
        XCTAssertNil(VietQR.parse(""))
        XCTAssertNil(VietQR.tlv("0099ab"))
    }

    func testSanitize() {
        XCTAssertEqual(VietQR.sanitize("Đóng tiền điện tháng 12!"), "Dong tien dien thang 12")
        XCTAssertEqual(VietQR.sanitize(String(repeating: "a", count: 40)).count, 25)
    }

    func testInvalidInput() {
        XCTAssertNil(VietQR.payload(bin: "97042", accountNumber: "123", amount: 1000))
        XCTAssertNil(VietQR.payload(bin: "970422", accountNumber: "", amount: 1000))
        XCTAssertNil(VietQR.payload(bin: "970422", accountNumber: "123", amount: 0))
    }
}
