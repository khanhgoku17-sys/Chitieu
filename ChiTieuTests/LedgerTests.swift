import XCTest
import SwiftData
@testable import ChiTieu

@MainActor
final class LedgerTests: XCTestCase {
    private var containers: [ModelContainer] = []

    private func makeContext() throws -> ModelContext {
        let schema = Schema(AppSchema.models)
        let config = ModelConfiguration(UUID().uuidString, schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: config)
        containers.append(container)
        return container.mainContext
    }

    func testPartialThenFullPaymentAndUndo() throws {
        let ctx = try makeContext()
        let momo = Account(name: "Momo", kind: .ewallet, openingBalance: 500_000,
                           startDate: .distantPast, canSendMoney: true)
        let debt = Debt(direction: .iOwe, contact: nil, amount: 100_000)
        ctx.insert(momo)
        ctx.insert(debt)
        try ctx.save()

        let first = try XCTUnwrap(Ledger.settle(debt, amount: 30_000, account: momo, context: ctx))
        XCTAssertEqual(first.amount, -30_000)
        XCTAssertEqual(debt.remaining, 70_000)
        XCTAssertEqual(debt.status, .open)

        // Trả dư thì chỉ ghi phần còn lại
        let second = try XCTUnwrap(Ledger.settle(debt, amount: 999_000, account: momo, context: ctx))
        XCTAssertEqual(second.amount, -70_000)
        XCTAssertEqual(debt.status, .settled)

        Ledger.delete(second, context: ctx)
        XCTAssertEqual(debt.remaining, 70_000)
        XCTAssertEqual(debt.status, .open)
    }

    func testCollectingAddsMoney() throws {
        let ctx = try makeContext()
        let cash = Account(name: "Tiền mặt", kind: .cash, startDate: .distantPast)
        let debt = Debt(direction: .owedToMe, contact: nil, amount: 50_000)
        ctx.insert(cash)
        ctx.insert(debt)
        try ctx.save()
        let txn = try XCTUnwrap(Ledger.settle(debt, amount: 50_000, account: cash, context: ctx))
        XCTAssertEqual(txn.amount, 50_000)
        XCTAssertEqual(debt.status, .settled)
    }

    func testRecordPendingPaymentUsesMomo() throws {
        let ctx = try makeContext()
        let bank = Account(name: "MB", kind: .bank, startDate: .distantPast, sortOrder: 0)
        let momo = Account(name: "Momo", kind: .ewallet, startDate: .distantPast, sortOrder: 2, canSendMoney: true)
        let debt = Debt(direction: .iOwe, contact: nil, amount: 80_000)
        ctx.insert(bank)
        ctx.insert(momo)
        ctx.insert(debt)
        try ctx.save()
        Ledger.record(PendingPayment(amount: 80_000, note: "", contactID: nil, debtID: debt.id,
                                     recipientName: "A"), context: ctx)
        let txns = try ctx.fetch(FetchDescriptor<Txn>())
        XCTAssertEqual(txns.count, 1)
        XCTAssertEqual(txns.first?.account?.name, "Momo")
        XCTAssertEqual(debt.status, .settled)
    }

    func testPendingPaymentPersists() {
        let defaults = UserDefaults(suiteName: "test-\(UUID())")!
        let p = PendingPayment(amount: 1, note: "x", contactID: UUID(), debtID: nil, recipientName: "B")
        p.save(to: defaults)
        XCTAssertEqual(PendingPayment.load(from: defaults), p)
        PendingPayment.clear(from: defaults)
        XCTAssertNil(PendingPayment.load(from: defaults))
    }

    func testAutoBackupKeepsEightNewest() {
        let names = (1...11).map { String(format: "ChiTieu-auto-2026-12-%02d-0800.chitieu", $0) }
        let deleted = AutoBackup.filesToDelete(names + ["khac.txt", "ChiTieu-2026-01-01-0000.chitieu"])
        XCTAssertEqual(Set(deleted), Set(names.prefix(3)))
    }
}
