import SwiftUI
import SwiftData

struct TransactionsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Txn.date, order: .reverse) private var allTxns: [Txn]
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Contact.name) private var contacts: [Contact]
    @Query(sort: \Category.sortOrder) private var categories: [Category]

    @State private var month: Date? = Calendar.current.dateInterval(of: .month, for: .now)?.start
    @State private var accountID: UUID?
    @State private var contactID: UUID?
    @State private var categoryID: UUID?
    @State private var search = ""
    @State private var showAdd = false

    private var filtered: [Txn] {
        let cal = Calendar.current
        let interval = month.flatMap { cal.dateInterval(of: .month, for: $0) }
        let q = search.trimmingCharacters(in: .whitespaces)
        return allTxns.filter { t in
            if let interval, !interval.contains(t.date) { return false }
            if let accountID, t.account?.id != accountID { return false }
            if let contactID, t.contact?.id != contactID { return false }
            if let categoryID, t.category?.id != categoryID { return false }
            if !q.isEmpty, !t.note.localizedStandardContains(q) { return false }
            return true
        }
    }

    private struct DayGroup: Identifiable {
        let day: Date
        let items: [Txn]
        var id: Date { day }
    }

    private var grouped: [DayGroup] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.date) }
        return dict.keys.sorted(by: >).map { DayGroup(day: $0, items: dict[$0] ?? []) }
    }

    private var summary: (expense: Int, income: Int) {
        var e = 0, i = 0
        for t in filtered where t.countsAsIncomeExpense {
            if t.amount < 0 { e -= t.amount } else { i += t.amount }
        }
        return (e, i)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    filterBar
                    HStack {
                        Text("Chi").foregroundStyle(.secondary)
                        AmountText(amount: -summary.expense)
                        Spacer()
                        Text("Thu").foregroundStyle(.secondary)
                        AmountText(amount: summary.income)
                    }
                    .font(.subheadline)
                }
                ForEach(grouped) { group in
                    Section(group.day.shortVN) {
                        ForEach(group.items) { t in
                            NavigationLink { TxnDetailView(txn: t) } label: { TxnRow(txn: t) }
                        }
                        .onDelete { idx in
                            for i in idx { delete(group.items[i]) }
                        }
                    }
                }
                if filtered.isEmpty {
                    ContentUnavailableView("Không có giao dịch", systemImage: "tray")
                }
            }
            .searchable(text: $search, prompt: "Tìm theo ghi chú")
            .navigationTitle("Giao dịch")
            .overlay(alignment: .bottomTrailing) { AddButton { showAdd = true } }
            .sheet(isPresented: $showAdd) { AddTxnView() }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Button("Tất cả") { month = nil }
                    ForEach(recentMonths, id: \.self) { m in
                        Button(m.formatted(.dateTime.month(.twoDigits).year())) { month = m }
                    }
                } label: {
                    filterLabel(month.map { "Tháng " + $0.formatted(.dateTime.month(.twoDigits).year()) } ?? "Mọi tháng",
                                active: month != nil)
                }
                Menu {
                    Button("Tất cả") { accountID = nil }
                    ForEach(accounts) { a in Button(a.name) { accountID = a.id } }
                } label: {
                    filterLabel(accounts.first { $0.id == accountID }?.name ?? "Tài khoản", active: accountID != nil)
                }
                Menu {
                    Button("Tất cả") { contactID = nil }
                    ForEach(contacts) { c in Button(c.displayName) { contactID = c.id } }
                } label: {
                    filterLabel(contacts.first { $0.id == contactID }?.name ?? "Người", active: contactID != nil)
                }
                Menu {
                    Button("Tất cả") { categoryID = nil }
                    ForEach(categories) { c in Button(c.name) { categoryID = c.id } }
                } label: {
                    filterLabel(categories.first { $0.id == categoryID }?.name ?? "Danh mục", active: categoryID != nil)
                }
            }
        }
    }

    private func filterLabel(_ text: String, active: Bool) -> some View {
        HStack(spacing: 2) {
            Text(text)
            Image(systemName: "chevron.down").font(.caption2)
        }
        .font(.subheadline)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(active ? Color.accentColor.opacity(0.2) : Color(.secondarySystemBackground), in: Capsule())
    }

    private var recentMonths: [Date] {
        let cal = Calendar.current
        guard let start = cal.dateInterval(of: .month, for: .now)?.start else { return [] }
        return (0..<24).compactMap { cal.date(byAdding: .month, value: -$0, to: start) }
    }

    private func delete(_ t: Txn) {
        // Xoá cả giao dịch đối ứng nếu là chuyển nội bộ
        if let tid = t.transferID {
            for other in allTxns where other.transferID == tid && other.id != t.id {
                context.delete(other)
            }
        }
        BillStore.deleteFiles(for: t)
        context.delete(t)
        try? context.save()
    }
}

/// Một dòng giao dịch: giờ, ±số tiền, tài khoản, người (kèm biệt danh), ghi chú, danh mục, biểu tượng bill.
struct TxnRow: View {
    let txn: Txn

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: txn.category?.icon ?? (txn.isTransfer ? "arrow.left.arrow.right" : "circle.dashed"))
                .frame(width: 24)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).lineLimit(1)
                    if !txn.attachments.isEmpty {
                        Image(systemName: "paperclip").font(.caption).foregroundStyle(.secondary)
                    }
                    if txn.needsReview {
                        Image(systemName: "exclamationmark.circle.fill").font(.caption).foregroundStyle(.orange)
                    }
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer()
            AmountText(amount: txn.amount)
        }
    }

    private var title: String {
        if let c = txn.contact { return (txn.amount >= 0 ? "Từ " : "Cho ") + c.displayName }
        if !txn.note.isEmpty { return txn.note }
        return txn.category?.name ?? txn.source.label
    }

    private var subtitle: String {
        var parts = [txn.date.timeVN, txn.account?.name ?? "?"]
        if txn.contact != nil, !txn.note.isEmpty { parts.append(txn.note) }
        if let c = txn.category { parts.append(c.name) }
        if txn.source != .manual { parts.append(txn.source.label) }
        return parts.joined(separator: " · ")
    }
}
