import AppIntents
import SwiftData
import Foundation

/// "Ghi chi tiêu": gắn được vào Action Button / Back Tap / Siri. Chạy nền, không mở app.
struct GhiChiTieuIntent: AppIntent {
    static let title: LocalizedStringResource = "Ghi chi tiêu"

    @Parameter(title: "Số tiền", requestValueDialog: "Chi bao nhiêu tiền?")
    var amount: Int

    @Parameter(title: "Ghi chú")
    var note: String?

    @Parameter(title: "Tài khoản", optionsProvider: AccountNameOptions())
    var accountName: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = AppContainer.shared.mainContext
        Seeder.seedIfNeeded(context)
        let accounts = try context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))
            .filter { !$0.isArchived }
        let lastID = UserDefaults.standard.string(forKey: PrefKey.lastAccountID)
        let account = accounts.first { $0.name == accountName }
            ?? accounts.first { $0.id.uuidString == lastID }
            ?? accounts.first
        guard let account, amount != 0 else {
            return .result(dialog: IntentDialog(stringLiteral: "Chưa ghi được: cần số tiền khác 0 và một tài khoản."))
        }
        let value = abs(amount)
        context.insert(Txn(account: account, amount: -value, note: note ?? ""))
        try context.save()
        return .result(dialog: IntentDialog(stringLiteral: "Đã ghi chi \(Money.format(value)) từ \(account.name)."))
    }
}

struct AccountNameOptions: DynamicOptionsProvider {
    @MainActor
    func results() async throws -> [String] {
        try AppContainer.shared.mainContext
            .fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.sortOrder)]))
            .filter { !$0.isArchived }
            .map(\.name)
    }
}

/// "Tôi nợ ai": đọc danh sách các khoản mình đang nợ.
struct ToiNoAiIntent: AppIntent {
    static let title: LocalizedStringResource = "Tôi nợ ai"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let debts = try AppContainer.shared.mainContext.fetch(FetchDescriptor<Debt>())
            .filter { $0.status == .open && $0.direction == .iOwe && $0.remaining > 0 }
        guard !debts.isEmpty else {
            return .result(dialog: IntentDialog(stringLiteral: "Bạn không nợ ai."))
        }
        let total = debts.reduce(0) { $0 + $1.remaining }
        let lines = debts.map { "\($0.contact?.name ?? "Không rõ"): \(Money.format($0.remaining))" }
        let text = "Bạn đang nợ \(Money.format(total)). " + lines.joined(separator: "; ")
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct ChiTieuShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: GhiChiTieuIntent(),
                    phrases: ["Ghi chi tiêu trong \(.applicationName)", "\(.applicationName) ghi chi"],
                    shortTitle: "Ghi chi tiêu",
                    systemImageName: "minus.circle")
        AppShortcut(intent: ToiNoAiIntent(),
                    phrases: ["Tôi nợ ai trong \(.applicationName)", "\(.applicationName) tôi nợ ai"],
                    shortTitle: "Tôi nợ ai",
                    systemImageName: "person.2")
    }
}
