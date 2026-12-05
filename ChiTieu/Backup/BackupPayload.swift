import Foundation

/// Nội dung JSON bên trong file .chitieu (data.json trong zip).
struct BackupPayload: Codable, Sendable {
    static let currentVersion = 1

    var formatVersion: Int = BackupPayload.currentVersion
    var createdAt: Date
    /// nil = sao lưu toàn bộ
    var rangeStart: Date?
    var includesBills: Bool
    var accounts: [AccountDTO]
    var txns: [TxnDTO]
    var contacts: [ContactDTO]
    var categories: [CategoryDTO]
    var debts: [DebtDTO]
    var templates: [TemplateDTO]
    var inbox: [InboxDTO]
    var settings: [String: String]

    struct AccountDTO: Codable, Sendable, Equatable {
        var id: UUID
        var name: String
        var kind: String
        var openingBalance: Int
        var startDate: Date
        var syncSource: String
        var sortOrder: Int
        var isArchived: Bool
        var canSendMoney: Bool
    }

    struct AttachmentDTO: Codable, Sendable, Equatable {
        var id: UUID
        var fileName: String
        var createdAt: Date
    }

    struct TxnDTO: Codable, Sendable, Equatable {
        var id: UUID
        var accountID: UUID?
        var date: Date
        var amount: Int
        var contactID: UUID?
        var note: String
        var categoryID: UUID?
        var source: String
        var bankRef: String?
        var debtID: UUID?
        var needsReview: Bool
        var transferID: UUID?
        var rawText: String?
        var createdAt: Date
        var attachments: [AttachmentDTO]
    }

    struct ContactDTO: Codable, Sendable, Equatable {
        var id: UUID
        var name: String
        var nickname: String
        var bankBIN: String
        var bankAccountNumber: String
        var bankAccountHolder: String
        var momoPhone: String
        var createdAt: Date
    }

    struct CategoryDTO: Codable, Sendable, Equatable {
        var id: UUID
        var name: String
        var kind: String
        var icon: String
        var sortOrder: Int
    }

    struct DebtDTO: Codable, Sendable, Equatable {
        var id: UUID
        var direction: String
        var contactID: UUID?
        var amount: Int
        var paid: Int
        var dueDate: Date?
        var note: String
        var status: String
        var createdAt: Date
    }

    struct TemplateDTO: Codable, Sendable, Equatable {
        var id: UUID
        var name: String
        var accountID: UUID?
        var contactID: UUID?
        var amount: Int?
        var note: String
        var categoryID: UUID?
        var sortOrder: Int
    }

    struct InboxDTO: Codable, Sendable, Equatable {
        var id: UUID
        var receivedAt: Date
        var source: String
        var rawText: String
        var isResolved: Bool
    }
}

/// Thông tin xem trước trước khi khôi phục.
struct BackupPreview: Sendable {
    var createdAt: Date
    var rangeStart: Date?
    var txnCount: Int
    var firstDate: Date?
    var lastDate: Date?
    var billCount: Int
    var contactCount: Int
    var openDebtCount: Int
    var balances: [(name: String, balance: Int)]

    init(payload p: BackupPayload, billCount: Int) {
        createdAt = p.createdAt
        rangeStart = p.rangeStart
        txnCount = p.txns.count
        firstDate = p.txns.map(\.date).min()
        lastDate = p.txns.map(\.date).max()
        self.billCount = billCount
        contactCount = p.contacts.count
        openDebtCount = p.debts.filter { $0.status == DebtStatus.open.rawValue }.count
        balances = p.accounts.sorted { $0.sortOrder < $1.sortOrder }.map { a in
            let entries = p.txns.filter { $0.accountID == a.id }.map { BalanceCalculator.Entry(date: $0.date, amount: $0.amount) }
            return (a.name, BalanceCalculator.balance(opening: a.openingBalance, startDate: a.startDate, entries: entries))
        }
    }
}
