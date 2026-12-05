import Foundation
import SwiftData

// MARK: - Enum (lưu dạng String để SwiftData/predicate ổn định và dễ sao lưu)

enum AccountKind: String, Codable, CaseIterable, Sendable {
    case bank, ewallet, cash
    var label: String {
        switch self {
        case .bank: "Ngân hàng"
        case .ewallet: "Ví điện tử"
        case .cash: "Tiền mặt"
        }
    }
    var icon: String {
        switch self {
        case .bank: "building.columns"
        case .ewallet: "iphone"
        case .cash: "banknote"
        }
    }
}

enum SyncSource: String, Codable, CaseIterable, Sendable {
    case manual, timoEmail, mbSMS
    var label: String {
        switch self {
        case .manual: "Thủ công"
        case .timoEmail: "Email Timo"
        case .mbSMS: "SMS MB"
        }
    }
}

enum TxnSource: String, Codable, CaseIterable, Sendable {
    case manual, template, debtPayment, email, sms, ocr, adjustment, transfer
    var label: String {
        switch self {
        case .manual: "Ghi tay"
        case .template: "Mẫu"
        case .debtPayment: "Trả nợ"
        case .email: "Email"
        case .sms: "SMS"
        case .ocr: "OCR"
        case .adjustment: "Điều chỉnh"
        case .transfer: "Chuyển nội bộ"
        }
    }
}

enum CategoryKind: String, Codable, CaseIterable, Sendable {
    case expense, income
    var label: String { self == .expense ? "Chi" : "Thu" }
}

enum DebtDirection: String, Codable, CaseIterable, Sendable {
    case iOwe, owedToMe
    var label: String { self == .iOwe ? "Tôi nợ" : "Nợ tôi" }
}

enum DebtStatus: String, Codable, CaseIterable, Sendable {
    case open, settled, deleted
}

// MARK: - Account

@Model
final class Account {
    @Attribute(.unique) var id: UUID
    var name: String
    var kindRaw: String
    var openingBalance: Int
    var startDate: Date
    var syncSourceRaw: String
    var sortOrder: Int
    var isArchived: Bool
    /// Chỉ tài khoản có cờ này mới được dùng để chuyển tiền đi (Momo).
    var canSendMoney: Bool

    @Relationship(deleteRule: .cascade, inverse: \Txn.account)
    var txns: [Txn] = []

    init(id: UUID = UUID(), name: String, kind: AccountKind, openingBalance: Int = 0,
         startDate: Date = .now, syncSource: SyncSource = .manual, sortOrder: Int = 0,
         isArchived: Bool = false, canSendMoney: Bool = false) {
        self.id = id
        self.name = name
        self.kindRaw = kind.rawValue
        self.openingBalance = openingBalance
        self.startDate = startDate
        self.syncSourceRaw = syncSource.rawValue
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.canSendMoney = canSendMoney
    }

    var kind: AccountKind {
        get { AccountKind(rawValue: kindRaw) ?? .bank }
        set { kindRaw = newValue.rawValue }
    }
    var syncSource: SyncSource {
        get { SyncSource(rawValue: syncSourceRaw) ?? .manual }
        set { syncSourceRaw = newValue.rawValue }
    }

    /// Số dư hiện tại = số dư ban đầu + tổng giao dịch từ ngày bắt đầu.
    var balance: Int {
        BalanceCalculator.balance(opening: openingBalance, startDate: startDate,
                                  entries: txns.map { .init(date: $0.date, amount: $0.amount) })
    }
}

// MARK: - Contact

@Model
final class Contact {
    @Attribute(.unique) var id: UUID
    var name: String
    var nickname: String
    var bankBIN: String
    var bankAccountNumber: String
    var bankAccountHolder: String
    var momoPhone: String
    var createdAt: Date

    @Relationship(deleteRule: .nullify, inverse: \Txn.contact)
    var txns: [Txn] = []
    @Relationship(deleteRule: .nullify, inverse: \Debt.contact)
    var debts: [Debt] = []

    init(id: UUID = UUID(), name: String, nickname: String = "", bankBIN: String = "",
         bankAccountNumber: String = "", bankAccountHolder: String = "", momoPhone: String = "",
         createdAt: Date = .now) {
        self.id = id
        self.name = name
        self.nickname = nickname
        self.bankBIN = bankBIN
        self.bankAccountNumber = bankAccountNumber
        self.bankAccountHolder = bankAccountHolder
        self.momoPhone = momoPhone
        self.createdAt = createdAt
    }

    /// "Tên (biệt danh)" hoặc chỉ tên.
    var displayName: String {
        nickname.isEmpty ? name : "\(name) (\(nickname))"
    }

    /// Tổng còn nợ: (tôi nợ người này, người này nợ tôi)
    var debtTotals: (iOwe: Int, owedToMe: Int) {
        var a = 0, b = 0
        for d in debts where d.status == .open {
            if d.direction == .iOwe { a += d.remaining } else { b += d.remaining }
        }
        return (a, b)
    }
}

// MARK: - Category

@Model
final class Category {
    @Attribute(.unique) var id: UUID
    var name: String
    var kindRaw: String
    var icon: String
    var sortOrder: Int

    @Relationship(deleteRule: .nullify, inverse: \Txn.category)
    var txns: [Txn] = []

    init(id: UUID = UUID(), name: String, kind: CategoryKind, icon: String, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.kindRaw = kind.rawValue
        self.icon = icon
        self.sortOrder = sortOrder
    }

    var kind: CategoryKind {
        get { CategoryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }
}

// MARK: - Transaction (đặt tên Txn để không trùng SwiftUI.Transaction)

@Model
final class Txn {
    @Attribute(.unique) var id: UUID
    var account: Account?
    var date: Date
    /// Dương = tiền vào, âm = tiền ra. Đơn vị: đồng.
    var amount: Int
    var contact: Contact?
    var note: String
    var category: Category?
    var sourceRaw: String
    var bankRef: String?
    var debt: Debt?
    var needsReview: Bool
    /// Hai giao dịch cùng transferID tạo thành một lần chuyển nội bộ (không tính thu/chi).
    var transferID: UUID?
    /// Nguyên văn tin SMS/email đã sinh ra giao dịch (nếu có).
    var rawText: String?
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \Attachment.txn)
    var attachments: [Attachment] = []

    init(id: UUID = UUID(), account: Account?, date: Date = .now, amount: Int,
         contact: Contact? = nil, note: String = "", category: Category? = nil,
         source: TxnSource = .manual, bankRef: String? = nil, debt: Debt? = nil,
         needsReview: Bool = false, transferID: UUID? = nil, rawText: String? = nil,
         createdAt: Date = .now) {
        self.id = id
        self.account = account
        self.date = date
        self.amount = amount
        self.contact = contact
        self.note = note
        self.category = category
        self.sourceRaw = source.rawValue
        self.bankRef = bankRef
        self.debt = debt
        self.needsReview = needsReview
        self.transferID = transferID
        self.rawText = rawText
        self.createdAt = createdAt
    }

    var source: TxnSource {
        get { TxnSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }

    var isTransfer: Bool { transferID != nil }
    /// Có tính vào thu/chi không (loại trừ chuyển nội bộ và điều chỉnh số dư).
    var countsAsIncomeExpense: Bool { !isTransfer && source != .adjustment }
}

// MARK: - Debt

@Model
final class Debt {
    @Attribute(.unique) var id: UUID
    var directionRaw: String
    var contact: Contact?
    var amount: Int
    var paid: Int
    var dueDate: Date?
    var note: String
    var statusRaw: String
    var createdAt: Date

    @Relationship(deleteRule: .nullify, inverse: \Txn.debt)
    var payments: [Txn] = []

    init(id: UUID = UUID(), direction: DebtDirection, contact: Contact?, amount: Int,
         paid: Int = 0, dueDate: Date? = nil, note: String = "", status: DebtStatus = .open,
         createdAt: Date = .now) {
        self.id = id
        self.directionRaw = direction.rawValue
        self.contact = contact
        self.amount = amount
        self.paid = paid
        self.dueDate = dueDate
        self.note = note
        self.statusRaw = status.rawValue
        self.createdAt = createdAt
    }

    var direction: DebtDirection {
        get { DebtDirection(rawValue: directionRaw) ?? .iOwe }
        set { directionRaw = newValue.rawValue }
    }
    var status: DebtStatus {
        get { DebtStatus(rawValue: statusRaw) ?? .open }
        set { statusRaw = newValue.rawValue }
    }
    var remaining: Int { max(0, amount - paid) }
}

// MARK: - Attachment (ảnh bill lưu trong thư mục app)

@Model
final class Attachment {
    @Attribute(.unique) var id: UUID
    var txn: Txn?
    /// Tên file trong thư mục Documents/Bills
    var fileName: String
    var createdAt: Date

    init(id: UUID = UUID(), txn: Txn?, fileName: String, createdAt: Date = .now) {
        self.id = id
        self.txn = txn
        self.fileName = fileName
        self.createdAt = createdAt
    }
}

// MARK: - Template (mẫu giao dịch)

@Model
final class Template {
    @Attribute(.unique) var id: UUID
    var name: String
    var accountID: UUID?
    var contactID: UUID?
    var amount: Int?
    var note: String
    var categoryID: UUID?
    var sortOrder: Int

    init(id: UUID = UUID(), name: String, accountID: UUID? = nil, contactID: UUID? = nil,
         amount: Int? = nil, note: String = "", categoryID: UUID? = nil, sortOrder: Int = 0) {
        self.id = id
        self.name = name
        self.accountID = accountID
        self.contactID = contactID
        self.amount = amount
        self.note = note
        self.categoryID = categoryID
        self.sortOrder = sortOrder
    }
}

// MARK: - InboxItem ("Chờ phân loại": tin SMS/email không parse được)

@Model
final class InboxItem {
    @Attribute(.unique) var id: UUID
    var receivedAt: Date
    var sourceRaw: String
    var rawText: String
    var isResolved: Bool

    init(id: UUID = UUID(), receivedAt: Date = .now, source: TxnSource, rawText: String,
         isResolved: Bool = false) {
        self.id = id
        self.receivedAt = receivedAt
        self.sourceRaw = source.rawValue
        self.rawText = rawText
        self.isResolved = isResolved
    }
}

enum AppSchema {
    static var models: [any PersistentModel.Type] { [
        Account.self, Contact.self, Category.self, Txn.self, Debt.self,
        Attachment.self, Template.self, InboxItem.self,
    ] }
}
