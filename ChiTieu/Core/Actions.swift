import Foundation
import SwiftData

/// Khoản chuyển đang chờ xác nhận khi quay lại từ Momo.
/// Lưu vào UserDefaults để không mất nếu iOS đóng app trong lúc ở Momo.
struct PendingPayment: Codable, Equatable, Sendable {
    var amount: Int
    var note: String
    var contactID: UUID?
    var debtID: UUID?
    var recipientName: String

    private static let key = "pendingPayment"

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    static func load(from defaults: UserDefaults = .standard) -> PendingPayment? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(PendingPayment.self, from: data)
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

/// Thao tác trên giao dịch và công nợ.
@MainActor
enum Ledger {
    /// Ghi một lần trả/thu nợ: sinh giao dịch và cập nhật khoản nợ.
    /// "Tôi nợ" -> tiền ra; "Nợ tôi" -> tiền vào.
    @discardableResult
    static func settle(_ debt: Debt, amount: Int, account: Account, context: ModelContext, date: Date = .now) -> Txn? {
        let value = min(amount, debt.remaining)
        guard value > 0 else { return nil }
        let signed = debt.direction == .iOwe ? -value : value
        let fallback = debt.direction == .iOwe ? "Trả nợ" : "Thu nợ"
        let txn = Txn(account: account, date: date, amount: signed, contact: debt.contact,
                      note: debt.note.isEmpty ? fallback : debt.note, source: .debtPayment, debt: debt)
        context.insert(txn)
        debt.paid += value
        if debt.remaining == 0 { debt.status = .settled }
        try? context.save()
        return txn
    }

    /// Ghi khoản đã chuyển qua Momo (có hoặc không gắn công nợ).
    static func record(_ payment: PendingPayment, context: ModelContext) {
        let accounts = (try? context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        guard let momo = accounts.first(where: { $0.canSendMoney && !$0.isArchived }) ?? accounts.first else { return }
        if let debtID = payment.debtID,
           let debt = ((try? context.fetch(FetchDescriptor<Debt>())) ?? []).first(where: { $0.id == debtID }) {
            settle(debt, amount: payment.amount, account: momo, context: context)
            return
        }
        let contact = ((try? context.fetch(FetchDescriptor<Contact>())) ?? []).first { $0.id == payment.contactID }
        context.insert(Txn(account: momo, amount: -payment.amount, contact: contact, note: payment.note))
        try? context.save()
    }

    /// Xoá giao dịch: xoá cả vế đối ứng của chuyển nội bộ, hoàn lại số đã trả của khoản nợ, xoá ảnh bill.
    static func delete(_ txn: Txn, context: ModelContext) {
        if let tid = txn.transferID {
            let all = (try? context.fetch(FetchDescriptor<Txn>())) ?? []
            for other in all where other.transferID == tid && other.id != txn.id { context.delete(other) }
        }
        if let debt = txn.debt {
            debt.paid = max(0, debt.paid - abs(txn.amount))
            if debt.status == .settled && debt.remaining > 0 { debt.status = .open }
        }
        BillStore.deleteFiles(for: txn)
        context.delete(txn)
        try? context.save()
    }
}
