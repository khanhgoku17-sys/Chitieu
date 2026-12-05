import Foundation
import SwiftData

/// Tạo dữ liệu mặc định ở lần chạy đầu.
@MainActor
enum Seeder {
    static func seedIfNeeded(_ context: ModelContext) {
        let accCount = (try? context.fetchCount(FetchDescriptor<Account>())) ?? 0
        if accCount == 0 {
            let today = Calendar.current.startOfDay(for: .now)
            context.insert(Account(name: "MB Bank", kind: .bank, startDate: today, syncSource: .mbSMS, sortOrder: 0))
            context.insert(Account(name: "Timo", kind: .bank, startDate: today, syncSource: .timoEmail, sortOrder: 1))
            context.insert(Account(name: "Momo", kind: .ewallet, startDate: today, sortOrder: 2, canSendMoney: true))
            context.insert(Account(name: "Tiền mặt", kind: .cash, startDate: today, sortOrder: 3))
        }
        let catCount = (try? context.fetchCount(FetchDescriptor<Category>())) ?? 0
        if catCount == 0 {
            let expense: [(String, String)] = [
                ("Ăn uống", "fork.knife"), ("Đi lại", "car"), ("Mua sắm", "bag"),
                ("Hoá đơn", "doc.text"), ("Giải trí", "gamecontroller"), ("Sức khoẻ", "cross.case"),
                ("Học tập", "book"), ("Gia đình", "house"), ("Khác", "ellipsis.circle"),
            ]
            let income: [(String, String)] = [
                ("Lương", "briefcase"), ("Thưởng", "gift"), ("Được cho", "heart"), ("Thu khác", "plus.circle"),
            ]
            for (i, c) in expense.enumerated() {
                context.insert(Category(name: c.0, kind: .expense, icon: c.1, sortOrder: i))
            }
            for (i, c) in income.enumerated() {
                context.insert(Category(name: c.0, kind: .income, icon: c.1, sortOrder: i))
            }
        }
        try? context.save()
    }
}
