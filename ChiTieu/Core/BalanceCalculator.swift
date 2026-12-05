import Foundation

/// Tính số dư thuần (không phụ thuộc SwiftData) để dễ unit test.
enum BalanceCalculator {
    struct Entry: Sendable, Equatable {
        var date: Date
        var amount: Int
    }

    /// Số dư tại thời điểm `asOf` (bao gồm giao dịch đúng thời điểm đó).
    /// Giao dịch trước ngày bắt đầu của tài khoản bị bỏ qua.
    static func balance(opening: Int, startDate: Date, entries: [Entry], asOf: Date? = nil) -> Int {
        var total = opening
        for e in entries where e.date >= startDate {
            if let asOf, e.date > asOf { continue }
            total += e.amount
        }
        return total
    }

    /// Số dư ngay TRƯỚC thời điểm `date` (không gồm giao dịch tại `date`).
    static func balance(opening: Int, startDate: Date, entries: [Entry], before date: Date) -> Int {
        var total = opening
        for e in entries where e.date >= startDate && e.date < date {
            total += e.amount
        }
        return total
    }

    /// Giao dịch điều chỉnh cần sinh ra để số dư khớp số dư thật. 0 = không cần.
    static func adjustment(current: Int, actual: Int) -> Int {
        actual - current
    }

    /// Kết quả "cắt" một tài khoản theo khoảng sao lưu bắt đầu từ `rangeStart`.
    struct RangeCut: Sendable, Equatable {
        var opening: Int
        var startDate: Date
        /// Chỉ số (trong mảng entries gốc) các giao dịch được giữ.
        var keptIndices: [Int]
    }

    /// Sao lưu theo khoảng: nếu khoảng bắt đầu sau ngày bắt đầu tài khoản thì
    /// số dư đầu kỳ tại `rangeStart` trở thành số dư ban đầu mới,
    /// và chỉ giữ giao dịch từ `rangeStart` trở đi.
    /// `rangeStart == nil` nghĩa là toàn bộ.
    static func cut(opening: Int, startDate: Date, entries: [Entry], rangeStart: Date?) -> RangeCut {
        guard let rangeStart, rangeStart > startDate else {
            let kept = entries.indices.filter { entries[$0].date >= startDate }
            return RangeCut(opening: opening, startDate: startDate, keptIndices: kept)
        }
        let newOpening = balance(opening: opening, startDate: startDate, entries: entries, before: rangeStart)
        let kept = entries.indices.filter { entries[$0].date >= rangeStart }
        return RangeCut(opening: newOpening, startDate: rangeStart, keptIndices: kept)
    }
}

/// Khoảng thời gian sao lưu.
enum BackupRange: String, CaseIterable, Identifiable, Sendable {
    case week, month, threeMonths, sixMonths, all
    var id: String { rawValue }
    var label: String {
        switch self {
        case .week: "1 tuần"
        case .month: "1 tháng"
        case .threeMonths: "3 tháng"
        case .sixMonths: "6 tháng"
        case .all: "Toàn bộ"
        }
    }

    /// Mốc bắt đầu (đầu ngày) tính từ `now`; nil = toàn bộ.
    func start(from now: Date, calendar: Calendar = .current) -> Date? {
        let comp: DateComponents
        switch self {
        case .week: comp = DateComponents(day: -7)
        case .month: comp = DateComponents(month: -1)
        case .threeMonths: comp = DateComponents(month: -3)
        case .sixMonths: comp = DateComponents(month: -6)
        case .all: return nil
        }
        guard let d = calendar.date(byAdding: comp, to: now) else { return nil }
        return calendar.startOfDay(for: d)
    }
}
