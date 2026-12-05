import Foundation
import SwiftData

enum RestoreMode: Sendable { case replace, merge }

enum BackupError: Error, LocalizedError {
    case missingData
    case newerVersion
    case noPassword

    var errorDescription: String? {
        switch self {
        case .missingData: "File sao lưu thiếu dữ liệu"
        case .newerVersion: "File sao lưu được tạo bởi phiên bản app mới hơn"
        case .noPassword: "Chưa đặt mật khẩu sao lưu"
        }
    }
}

/// Tạo / đọc / khôi phục bản sao lưu.
/// File .chitieu = AES-256-GCM( zip( data.json + bills/* ) ).
@MainActor
enum BackupService {
    static let jsonName = "data.json"
    static let billPrefix = "bills/"
    /// Các khoá UserDefaults được sao lưu như "cài đặt".
    static let settingKeys = [PrefKey.lastAccountID]

    // MARK: - Tạo

    static func buildPayload(context: ModelContext, rangeStart: Date?, includeBills: Bool,
                             now: Date = .now, defaults: UserDefaults = .standard) throws -> BackupPayload {
        let accounts = try context.fetch(FetchDescriptor<Account>())
        let allTxns = try context.fetch(FetchDescriptor<Txn>())
        let debts = try context.fetch(FetchDescriptor<Debt>())

        var accountDTOs: [BackupPayload.AccountDTO] = []
        var keptTxns: [Txn] = []
        for a in accounts {
            let txns = allTxns.filter { $0.account?.id == a.id }
            let entries = txns.map { BalanceCalculator.Entry(date: $0.date, amount: $0.amount) }
            let cut = BalanceCalculator.cut(opening: a.openingBalance, startDate: a.startDate,
                                            entries: entries, rangeStart: rangeStart)
            keptTxns += cut.keptIndices.map { txns[$0] }
            accountDTOs.append(.init(id: a.id, name: a.name, kind: a.kindRaw, openingBalance: cut.opening,
                                     startDate: cut.startDate, syncSource: a.syncSourceRaw, sortOrder: a.sortOrder,
                                     isArchived: a.isArchived, canSendMoney: a.canSendMoney))
        }

        // Công nợ: mọi khoản còn mở + khoản được giao dịch trong khoảng tham chiếu.
        let referencedDebtIDs = Set(keptTxns.compactMap { $0.debt?.id })
        let keptDebts = debts.filter { $0.status == .open || referencedDebtIDs.contains($0.id) }

        let txnDTOs = keptTxns.sorted { $0.date < $1.date }.map { t in
            BackupPayload.TxnDTO(
                id: t.id, accountID: t.account?.id, date: t.date, amount: t.amount, contactID: t.contact?.id,
                note: t.note, categoryID: t.category?.id, source: t.sourceRaw, bankRef: t.bankRef,
                debtID: t.debt?.id, needsReview: t.needsReview, transferID: t.transferID, rawText: t.rawText,
                createdAt: t.createdAt,
                attachments: includeBills
                    ? t.attachments.map { .init(id: $0.id, fileName: $0.fileName, createdAt: $0.createdAt) }
                    : [])
        }

        var settings: [String: String] = [:]
        for k in settingKeys { if let v = defaults.string(forKey: k) { settings[k] = v } }

        return BackupPayload(
            createdAt: now,
            rangeStart: rangeStart,
            includesBills: includeBills,
            accounts: accountDTOs,
            txns: txnDTOs,
            contacts: try context.fetch(FetchDescriptor<Contact>()).map {
                .init(id: $0.id, name: $0.name, nickname: $0.nickname, bankBIN: $0.bankBIN,
                      bankAccountNumber: $0.bankAccountNumber, bankAccountHolder: $0.bankAccountHolder,
                      momoPhone: $0.momoPhone, createdAt: $0.createdAt)
            },
            categories: try context.fetch(FetchDescriptor<Category>()).map {
                .init(id: $0.id, name: $0.name, kind: $0.kindRaw, icon: $0.icon, sortOrder: $0.sortOrder)
            },
            debts: keptDebts.map {
                .init(id: $0.id, direction: $0.directionRaw, contactID: $0.contact?.id, amount: $0.amount,
                      paid: $0.paid, dueDate: $0.dueDate, note: $0.note, status: $0.statusRaw, createdAt: $0.createdAt)
            },
            templates: try context.fetch(FetchDescriptor<Template>()).map {
                .init(id: $0.id, name: $0.name, accountID: $0.accountID, contactID: $0.contactID,
                      amount: $0.amount, note: $0.note, categoryID: $0.categoryID, sortOrder: $0.sortOrder)
            },
            inbox: try context.fetch(FetchDescriptor<InboxItem>()).filter { !$0.isResolved }.map {
                .init(id: $0.id, receivedAt: $0.receivedAt, source: $0.sourceRaw, rawText: $0.rawText,
                      isResolved: $0.isResolved)
            },
            settings: settings)
    }

    /// Đóng gói payload (+ ảnh bill) thành zip rồi mã hoá.
    static func pack(_ payload: BackupPayload, password: String, billLoader: (String) -> Data? = { name in
        try? Data(contentsOf: BillStore.url(for: name))
    }, iterations: UInt32 = BackupCrypto.defaultIterations) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var entries: [(name: String, data: Data)] = [(jsonName, try encoder.encode(payload))]
        if payload.includesBills {
            for t in payload.txns {
                for a in t.attachments {
                    if let d = billLoader(a.fileName) { entries.append((billPrefix + a.fileName, d)) }
                }
            }
        }
        return try BackupCrypto.encrypt(ZipArchive.create(entries: entries), password: password, iterations: iterations)
    }

    static func makeBackup(context: ModelContext, range: BackupRange, includeBills: Bool,
                           password: String, now: Date = .now) throws -> Data {
        let payload = try buildPayload(context: context, rangeStart: range.start(from: now),
                                       includeBills: includeBills, now: now)
        return try pack(payload, password: password)
    }

    static func fileName(for date: Date = .now) -> String {
        let f = date.formatted(.iso8601.year().month().day().dateSeparator(.dash))
        let t = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
            .replacingOccurrences(of: ":", with: "")
        return "ChiTieu-\(f)-\(t).chitieu"
    }

    // MARK: - Đọc

    static func unpack(_ fileData: Data, password: String) throws -> (payload: BackupPayload, bills: [String: Data]) {
        let zip = try BackupCrypto.decrypt(fileData, password: password)
        let files = try ZipArchive.extract(zip)
        guard let json = files[jsonName] else { throw BackupError.missingData }
        let payload = try JSONDecoder().decode(BackupPayload.self, from: json)
        guard payload.formatVersion <= BackupPayload.currentVersion else { throw BackupError.newerVersion }
        var bills: [String: Data] = [:]
        for (name, data) in files where name.hasPrefix(billPrefix) {
            bills[String(name.dropFirst(billPrefix.count))] = data
        }
        return (payload, bills)
    }

    // MARK: - Khôi phục

    static func restore(_ payload: BackupPayload, bills: [String: Data], mode: RestoreMode,
                        context: ModelContext, defaults: UserDefaults = .standard,
                        billWriter: (String, Data) -> Void = { name, data in
                            try? data.write(to: BillStore.url(for: name), options: .atomic)
                        }) throws {
        if mode == .replace {
            // Xoá từng đối tượng (an toàn với quan hệ hơn batch delete).
            for m in try context.fetch(FetchDescriptor<Attachment>()) { context.delete(m) }
            for m in try context.fetch(FetchDescriptor<Txn>()) { context.delete(m) }
            for m in try context.fetch(FetchDescriptor<Debt>()) { context.delete(m) }
            for m in try context.fetch(FetchDescriptor<Template>()) { context.delete(m) }
            for m in try context.fetch(FetchDescriptor<InboxItem>()) { context.delete(m) }
            for m in try context.fetch(FetchDescriptor<Contact>()) { context.delete(m) }
            for m in try context.fetch(FetchDescriptor<Category>()) { context.delete(m) }
            for m in try context.fetch(FetchDescriptor<Account>()) { context.delete(m) }
            try context.save()
            if let files = try? FileManager.default.contentsOfDirectory(at: BillStore.directory, includingPropertiesForKeys: nil) {
                for f in files where !bills.keys.contains(f.lastPathComponent) {
                    try? FileManager.default.removeItem(at: f)
                }
            }
        }

        var accounts = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Account>()).map { ($0.id, $0) })
        var contacts = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Contact>()).map { ($0.id, $0) })
        var categories = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Category>()).map { ($0.id, $0) })
        var debts = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<Debt>()).map { ($0.id, $0) })
        let txnIDs = Set(try context.fetch(FetchDescriptor<Txn>()).map(\.id))
        let templateIDs = Set(try context.fetch(FetchDescriptor<Template>()).map(\.id))
        let inboxIDs = Set(try context.fetch(FetchDescriptor<InboxItem>()).map(\.id))

        for a in payload.accounts where accounts[a.id] == nil {
            let m = Account(id: a.id, name: a.name, kind: AccountKind(rawValue: a.kind) ?? .bank,
                            openingBalance: a.openingBalance, startDate: a.startDate,
                            syncSource: SyncSource(rawValue: a.syncSource) ?? .manual,
                            sortOrder: a.sortOrder, isArchived: a.isArchived, canSendMoney: a.canSendMoney)
            context.insert(m); accounts[a.id] = m
        }
        for c in payload.contacts where contacts[c.id] == nil {
            let m = Contact(id: c.id, name: c.name, nickname: c.nickname, bankBIN: c.bankBIN,
                            bankAccountNumber: c.bankAccountNumber, bankAccountHolder: c.bankAccountHolder,
                            momoPhone: c.momoPhone, createdAt: c.createdAt)
            context.insert(m); contacts[c.id] = m
        }
        for c in payload.categories where categories[c.id] == nil {
            let m = Category(id: c.id, name: c.name, kind: CategoryKind(rawValue: c.kind) ?? .expense,
                             icon: c.icon, sortOrder: c.sortOrder)
            context.insert(m); categories[c.id] = m
        }
        for d in payload.debts where debts[d.id] == nil {
            let m = Debt(id: d.id, direction: DebtDirection(rawValue: d.direction) ?? .iOwe,
                         contact: d.contactID.flatMap { contacts[$0] }, amount: d.amount, paid: d.paid,
                         dueDate: d.dueDate, note: d.note, status: DebtStatus(rawValue: d.status) ?? .open,
                         createdAt: d.createdAt)
            context.insert(m); debts[d.id] = m
        }
        for t in payload.txns where !txnIDs.contains(t.id) {
            let m = Txn(id: t.id, account: t.accountID.flatMap { accounts[$0] }, date: t.date, amount: t.amount,
                        contact: t.contactID.flatMap { contacts[$0] }, note: t.note,
                        category: t.categoryID.flatMap { categories[$0] },
                        source: TxnSource(rawValue: t.source) ?? .manual, bankRef: t.bankRef,
                        debt: t.debtID.flatMap { debts[$0] }, needsReview: t.needsReview,
                        transferID: t.transferID, rawText: t.rawText, createdAt: t.createdAt)
            context.insert(m)
            for a in t.attachments {
                guard let data = bills[a.fileName] else { continue }
                billWriter(a.fileName, data)
                context.insert(Attachment(id: a.id, txn: m, fileName: a.fileName, createdAt: a.createdAt))
            }
        }
        for t in payload.templates where !templateIDs.contains(t.id) {
            context.insert(Template(id: t.id, name: t.name, accountID: t.accountID, contactID: t.contactID,
                                    amount: t.amount, note: t.note, categoryID: t.categoryID, sortOrder: t.sortOrder))
        }
        for i in payload.inbox where !inboxIDs.contains(i.id) {
            context.insert(InboxItem(id: i.id, receivedAt: i.receivedAt, source: TxnSource(rawValue: i.source) ?? .sms,
                                     rawText: i.rawText, isResolved: i.isResolved))
        }
        if mode == .replace {
            for (k, v) in payload.settings where settingKeys.contains(k) { defaults.set(v, forKey: k) }
        }
        try context.save()
    }

    // MARK: - Bản an toàn trước khi Thay thế

    static var safetyDirectory: URL {
        let dir = URL.documentsDirectory.appending(path: "AutoBackups", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Sao lưu toàn bộ vào Documents/AutoBackups trước khi Thay thế. Trả về URL file.
    @discardableResult
    static func safetyBackup(context: ModelContext, password: String) throws -> URL {
        let data = try makeBackup(context: context, range: .all, includeBills: true, password: password)
        let url = safetyDirectory.appending(path: "truoc-khoi-phuc-" + fileName(), directoryHint: .notDirectory)
        try data.write(to: url, options: .atomic)
        return url
    }
}
