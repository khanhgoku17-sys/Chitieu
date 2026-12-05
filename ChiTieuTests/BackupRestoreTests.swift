import XCTest
import SwiftData
@testable import ChiTieu

@MainActor
final class BackupRestoreTests: XCTestCase {
    /// Giữ container sống suốt test (context không tự giữ container).
    private var containers: [ModelContainer] = []

    private func makeContext() throws -> ModelContext {
        let schema = Schema(AppSchema.models)
        let config = ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        containers.append(container)
        return container.mainContext
    }

    private func day(_ n: Int) -> Date {
        Date(timeIntervalSince1970: 1_780_000_000 + Double(n) * 86_400)
    }

    /// Dữ liệu mẫu: 1 tài khoản bắt đầu ngày 0 với 1.000.000, giao dịch ở ngày 1, 5, 20, 28.
    private func seed(_ ctx: ModelContext) -> (Account, Contact, ChiTieu.Category) {
        let acc = Account(name: "MB", kind: .bank, openingBalance: 1_000_000, startDate: day(0))
        let momo = Account(name: "Momo", kind: .ewallet, openingBalance: 0, startDate: day(0), canSendMoney: true)
        let c = Contact(name: "Nguyễn Văn A", nickname: "A béo", bankBIN: "970422", bankAccountNumber: "0123")
        let cat = ChiTieu.Category(name: "Ăn uống", kind: .expense, icon: "fork.knife")
        ctx.insert(acc); ctx.insert(momo); ctx.insert(c); ctx.insert(cat)
        ctx.insert(Txn(account: acc, date: day(1), amount: -50_000, contact: c, note: "phở", category: cat))
        ctx.insert(Txn(account: acc, date: day(5), amount: 300_000, note: "lương"))
        ctx.insert(Txn(account: acc, date: day(20), amount: -20_000, note: "cà phê", category: cat))
        ctx.insert(Txn(account: momo, date: day(28), amount: 70_000, note: "nạp"))
        // Nợ đã xong, cũ, không được tham chiếu -> không sao lưu theo khoảng; nợ mở -> luôn sao lưu
        ctx.insert(Debt(direction: .owedToMe, contact: c, amount: 100_000, status: .settled))
        ctx.insert(Debt(direction: .iOwe, contact: c, amount: 40_000, note: "trà sữa"))
        ctx.insert(Template(name: "Cà phê", accountID: acc.id, amount: 20_000))
        try? ctx.save()
        return (acc, c, cat)
    }

    func testRangeBackupCarriesOpeningBalanceAndRestoresSameBalance() throws {
        let src = try makeContext()
        let (acc, _, _) = seed(src)
        let originalBalance = acc.balance
        XCTAssertEqual(originalBalance, 1_230_000)

        // Khoảng bắt đầu ngày 10: giữ giao dịch ngày 20 (MB) và 28 (Momo)
        let payload = try BackupService.buildPayload(context: src, rangeStart: day(10), includeBills: false,
                                                     defaults: UserDefaults(suiteName: "test-\(UUID())")!)
        XCTAssertEqual(payload.txns.count, 2)
        let mb = try XCTUnwrap(payload.accounts.first { $0.id == acc.id })
        XCTAssertEqual(mb.openingBalance, 1_250_000)  // 1.000.000 − 50.000 + 300.000
        XCTAssertEqual(mb.startDate, day(10))
        XCTAssertEqual(payload.debts.count, 1)        // chỉ nợ còn mở
        XCTAssertEqual(payload.contacts.count, 1)
        XCTAssertEqual(payload.categories.count, 1)
        XCTAssertEqual(payload.templates.count, 1)

        // Mã hoá → giải mã → khôi phục vào kho trống
        let file = try BackupService.pack(payload, password: "mat-khau-123", iterations: 10_000)
        let (decoded, bills) = try BackupService.unpack(file, password: "mat-khau-123")
        XCTAssertTrue(bills.isEmpty)

        let dst = try makeContext()
        try BackupService.restore(decoded, bills: bills, mode: .replace, context: dst,
                                  defaults: UserDefaults(suiteName: "test-\(UUID())")!, billWriter: { _, _ in })
        let restored = try dst.fetch(FetchDescriptor<Account>())
        let rMB = try XCTUnwrap(restored.first { $0.id == acc.id })
        XCTAssertEqual(rMB.openingBalance, 1_250_000)
        XCTAssertEqual(rMB.balance, originalBalance)
        let rTxn = try XCTUnwrap(rMB.txns.first)
        XCTAssertEqual(rTxn.category?.name, "Ăn uống")
        XCTAssertEqual(try dst.fetchCount(FetchDescriptor<Debt>()), 1)
    }

    func testWrongPasswordFails() throws {
        let src = try makeContext()
        _ = seed(src)
        let payload = try BackupService.buildPayload(context: src, rangeStart: nil, includeBills: false)
        let file = try BackupService.pack(payload, password: "dung", iterations: 10_000)
        XCTAssertThrowsError(try BackupService.unpack(file, password: "sai"))
    }

    func testMergeAddsOnlyMissingByID() throws {
        let src = try makeContext()
        _ = seed(src)
        let payload = try BackupService.buildPayload(context: src, rangeStart: nil, includeBills: false)

        let dst = try makeContext()
        try BackupService.restore(payload, bills: [:], mode: .merge, context: dst, billWriter: { _, _ in })
        try BackupService.restore(payload, bills: [:], mode: .merge, context: dst, billWriter: { _, _ in })
        XCTAssertEqual(try dst.fetchCount(FetchDescriptor<Txn>()), 4)
        XCTAssertEqual(try dst.fetchCount(FetchDescriptor<Account>()), 2)

        // Thêm một giao dịch riêng ở đích: gộp không xoá nó
        let acc = try XCTUnwrap(try dst.fetch(FetchDescriptor<Account>()).first { $0.name == "MB" })
        dst.insert(Txn(account: acc, date: day(30), amount: -1_000))
        try dst.save()
        try BackupService.restore(payload, bills: [:], mode: .merge, context: dst, billWriter: { _, _ in })
        XCTAssertEqual(try dst.fetchCount(FetchDescriptor<Txn>()), 5)
    }

    func testBillsRoundTrip() throws {
        let src = try makeContext()
        let (acc, _, _) = seed(src)
        let t = Txn(account: acc, date: day(29), amount: -10_000, note: "có bill")
        src.insert(t)
        src.insert(Attachment(txn: t, fileName: "abc.jpg"))
        try src.save()
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0x01, 0x02, 0xFF, 0xD9])

        let payload = try BackupService.buildPayload(context: src, rangeStart: nil, includeBills: true)
        let file = try BackupService.pack(payload, password: "pw", billLoader: { $0 == "abc.jpg" ? jpeg : nil },
                                          iterations: 10_000)
        let (decoded, bills) = try BackupService.unpack(file, password: "pw")
        XCTAssertEqual(bills["abc.jpg"], jpeg)

        var written: [String: Data] = [:]
        let dst = try makeContext()
        try BackupService.restore(decoded, bills: bills, mode: .merge, context: dst, billWriter: { written[$0] = $1 })
        XCTAssertEqual(written["abc.jpg"], jpeg)
        XCTAssertEqual(try dst.fetchCount(FetchDescriptor<Attachment>()), 1)
    }
}
