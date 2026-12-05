import XCTest
@testable import ChiTieu

final class MoneyTests: XCTestCase {
    func testGrouped() {
        XCTAssertEqual(Money.grouped(0), "0")
        XCTAssertEqual(Money.grouped(999), "999")
        XCTAssertEqual(Money.grouped(1_000), "1.000")
        XCTAssertEqual(Money.grouped(173_227), "173.227")
        XCTAssertEqual(Money.grouped(1_234_567), "1.234.567")
        XCTAssertEqual(Money.grouped(-627_503), "-627.503")
    }

    func testFormat() {
        XCTAssertEqual(Money.format(50_000), "50.000 đ")
        XCTAssertEqual(Money.format(50_000, signed: true), "+50.000 đ")
        XCTAssertEqual(Money.format(-50_000), "−50.000 đ")
    }

    func testParseDigits() {
        XCTAssertEqual(Money.parseDigits("173,227"), 173_227)
        XCTAssertEqual(Money.parseDigits("173.227 VND"), 173_227)
        XCTAssertEqual(Money.parseDigits("1 000 000đ"), 1_000_000)
        XCTAssertNil(Money.parseDigits("abc"))
    }
}

final class BalanceCalculatorTests: XCTestCase {
    private let cal = Calendar(identifier: .gregorian)
    private func d(_ day: Int, _ month: Int = 12, hour: Int = 12) -> Date {
        cal.date(from: DateComponents(timeZone: TimeZone(identifier: "Asia/Ho_Chi_Minh"),
                                      year: 2026, month: month, day: day, hour: hour))!
    }

    func testBalanceIsOpeningPlusSum() {
        let entries: [BalanceCalculator.Entry] = [
            .init(date: d(2), amount: -50_000),
            .init(date: d(3), amount: 200_000),
            .init(date: d(4), amount: -30_000),
        ]
        XCTAssertEqual(BalanceCalculator.balance(opening: 100_000, startDate: d(1), entries: entries), 220_000)
    }

    func testEntriesBeforeStartDateIgnored() {
        let entries: [BalanceCalculator.Entry] = [
            .init(date: d(1), amount: -999_000),
            .init(date: d(5), amount: 10_000),
        ]
        XCTAssertEqual(BalanceCalculator.balance(opening: 0, startDate: d(3), entries: entries), 10_000)
    }

    func testBalanceAsOfAndBefore() {
        let entries: [BalanceCalculator.Entry] = [
            .init(date: d(2), amount: 10), .init(date: d(3), amount: 20), .init(date: d(4), amount: 40),
        ]
        XCTAssertEqual(BalanceCalculator.balance(opening: 0, startDate: d(1), entries: entries, asOf: d(3)), 30)
        XCTAssertEqual(BalanceCalculator.balance(opening: 0, startDate: d(1), entries: entries, before: d(3)), 10)
    }

    func testAdjustment() {
        XCTAssertEqual(BalanceCalculator.adjustment(current: 627_503, actual: 600_000), -27_503)
        XCTAssertEqual(BalanceCalculator.adjustment(current: 100, actual: 100), 0)
    }

    func testCutWithRangeAfterStart() {
        let entries: [BalanceCalculator.Entry] = [
            .init(date: d(2), amount: 100), .init(date: d(10), amount: -30), .init(date: d(20), amount: 5),
        ]
        let cut = BalanceCalculator.cut(opening: 1_000, startDate: d(1), entries: entries, rangeStart: d(10, hour: 0))
        XCTAssertEqual(cut.opening, 1_100)
        XCTAssertEqual(cut.startDate, d(10, hour: 0))
        XCTAssertEqual(cut.keptIndices, [1, 2])
        // Số dư cuối không đổi sau khi cắt
        let kept = cut.keptIndices.map { entries[$0] }
        XCTAssertEqual(BalanceCalculator.balance(opening: cut.opening, startDate: cut.startDate, entries: kept),
                       BalanceCalculator.balance(opening: 1_000, startDate: d(1), entries: entries))
    }

    func testCutWithRangeBeforeStartOrAll() {
        let entries: [BalanceCalculator.Entry] = [.init(date: d(5), amount: 7)]
        let c1 = BalanceCalculator.cut(opening: 3, startDate: d(4), entries: entries, rangeStart: d(1))
        XCTAssertEqual(c1, .init(opening: 3, startDate: d(4), keptIndices: [0]))
        let c2 = BalanceCalculator.cut(opening: 3, startDate: d(4), entries: entries, rangeStart: nil)
        XCTAssertEqual(c2, c1)
    }

    func testBackupRangeStart() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
        let now = d(6, hour: 15)
        XCTAssertNil(BackupRange.all.start(from: now, calendar: c))
        XCTAssertEqual(BackupRange.week.start(from: now, calendar: c), c.startOfDay(for: d(29, 11)))
        XCTAssertEqual(BackupRange.month.start(from: now, calendar: c), c.startOfDay(for: d(6, 11)))
    }
}

final class ProvisionInfoTests: XCTestCase {
    func testParsesExpirationDate() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>ExpirationDate</key><date>2027-11-30T10:00:00Z</date>
        <key>Name</key><string>Test</string>
        </dict></plist>
        """
        var data = Data([0x30, 0x82, 0x01, 0x02, 0xFF, 0x00]) // rác CMS phía trước
        data.append(Data(plist.utf8))
        data.append(Data([0xA0, 0x00, 0x31]))
        let date = try XCTUnwrap(ProvisionInfo.expirationDate(fromProfileData: data))
        XCTAssertEqual(date, ISO8601DateFormatter().date(from: "2027-11-30T10:00:00Z"))
    }

    func testMissingProfile() {
        XCTAssertNil(ProvisionInfo.expirationDate(fromProfileData: Data("nothing".utf8)))
    }
}
