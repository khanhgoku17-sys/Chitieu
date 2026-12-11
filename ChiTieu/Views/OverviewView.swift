import SwiftUI
import SwiftData

struct OverviewView: View {
    @Query(filter: #Predicate<Account> { !$0.isArchived }, sort: \Account.sortOrder)
    private var accounts: [Account]
    @Query(sort: \Txn.date, order: .reverse) private var txns: [Txn]
    @Query(filter: #Predicate<Debt> { $0.statusRaw == "open" }) private var openDebts: [Debt]
    @Query(filter: #Predicate<InboxItem> { !$0.isResolved }) private var inbox: [InboxItem]
    @AppStorage(PrefKey.lastBackupDate) private var lastBackup: Double = 0

    @State private var showAdd = false
    @State private var showTransfer = false
    @State private var adjusting: Account?
    @State private var paying: PayRequest?

    private var totalBalance: Int { accounts.reduce(0) { $0 + $1.balance } }

    private var monthTotals: (expense: Int, income: Int) {
        let cal = Calendar.current
        guard let start = cal.dateInterval(of: .month, for: .now)?.start else { return (0, 0) }
        var e = 0, i = 0
        for t in txns where t.date >= start && t.countsAsIncomeExpense {
            if t.amount < 0 { e += -t.amount } else { i += t.amount }
        }
        return (e, i)
    }

    private var debtTotals: (iOwe: Int, owedToMe: Int) {
        var a = 0, b = 0
        for d in openDebts { if d.direction == .iOwe { a += d.remaining } else { b += d.remaining } }
        return (a, b)
    }

    private var reviewCount: Int { inbox.count + txns.filter(\.needsReview).count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Tổng số dư").font(.subheadline).foregroundStyle(.secondary)
                        Text(Money.format(totalBalance)).font(.largeTitle.bold().monospacedDigit())
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Button { paying = PayRequest() } label: {
                        Label("Chuyển tiền qua Momo", systemImage: "paperplane.fill").font(.headline)
                    }
                }

                warningSection

                Section("Tài khoản") {
                    ForEach(accounts) { acc in
                        Button { adjusting = acc } label: {
                            HStack {
                                Image(systemName: acc.kind.icon).frame(width: 24)
                                Text(acc.name)
                                Spacer()
                                Text(Money.format(acc.balance)).monospacedDigit()
                            }
                        }
                        .foregroundStyle(.primary)
                    }
                }

                Section("Tháng này") {
                    LabeledContent("Chi") { AmountText(amount: -monthTotals.expense) }
                    LabeledContent("Thu") { AmountText(amount: monthTotals.income) }
                }

                Section("Công nợ") {
                    LabeledContent("Tôi nợ") { Text(Money.format(debtTotals.iOwe)).monospacedDigit() }
                    LabeledContent("Nợ tôi") { Text(Money.format(debtTotals.owedToMe)).monospacedDigit() }
                }

                if reviewCount > 0 {
                    Section {
                        NavigationLink {
                            ReviewInboxView()
                        } label: {
                            Label("Chờ phân loại: \(reviewCount)", systemImage: "tray.full")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
            .navigationTitle("Tổng quan")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showTransfer = true } label: { Image(systemName: "arrow.left.arrow.right.circle") }
                        .accessibilityLabel("Chuyển giữa tài khoản")
                }
            }
            .overlay(alignment: .bottomTrailing) { AddButton { showAdd = true } }
            .sheet(isPresented: $showAdd) { AddTxnView() }
            .sheet(item: $paying) { PayView(request: $0) }
            .sheet(isPresented: $showTransfer) { TransferView() }
            .sheet(item: $adjusting) { AdjustBalanceView(account: $0) }
        }
    }

    @ViewBuilder private var warningSection: some View {
        let backupAge = lastBackup == 0 ? Int.max
            : ProvisionInfo.daysLeft(until: .now, now: Date(timeIntervalSince1970: lastBackup))
        let certDays = ProvisionInfo.expirationDate().map { ProvisionInfo.daysLeft(until: $0) }
        if backupAge > 7 || (certDays ?? Int.max) < 14 {
            Section {
                if backupAge > 7 {
                    Label(lastBackup == 0 ? "Chưa sao lưu lần nào" : "Đã \(backupAge) ngày chưa sao lưu",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
                if let d = certDays, d < 14 {
                    Label(d < 0 ? "Chứng chỉ đã hết hạn" : "Chứng chỉ còn \(d) ngày — nhớ sao lưu và ký lại",
                          systemImage: "clock.badge.exclamationmark")
                        .foregroundStyle(.red)
                }
            }
        }
    }
}

struct AddButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.title2.bold())
                .foregroundStyle(.white)
                .frame(width: 58, height: 58)
                .background(Color.accentColor, in: Circle())
                .shadow(radius: 4, y: 2)
        }
        .padding(20)
        .accessibilityLabel("Ghi giao dịch")
    }
}

/// Danh sách giao dịch cần xem lại + tin chưa phân loại.
struct ReviewInboxView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Txn> { $0.needsReview }, sort: \Txn.date, order: .reverse)
    private var review: [Txn]
    @Query(filter: #Predicate<InboxItem> { !$0.isResolved }, sort: \InboxItem.receivedAt, order: .reverse)
    private var inbox: [InboxItem]

    var body: some View {
        List {
            if !inbox.isEmpty {
                Section("Tin chưa đọc được") {
                    ForEach(inbox) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.receivedAt.shortVN + " " + item.receivedAt.timeVN)
                                .font(.caption).foregroundStyle(.secondary)
                            Text(item.rawText).font(.callout).textSelection(.enabled)
                        }
                        .swipeActions {
                            Button("Đã xử lý") { item.isResolved = true; try? context.save() }.tint(.green)
                        }
                    }
                }
            }
            if !review.isEmpty {
                Section("Giao dịch cần xem lại") {
                    ForEach(review) { t in
                        NavigationLink { TxnDetailView(txn: t) } label: { TxnRow(txn: t) }
                            .swipeActions {
                                Button("Đã xem") { t.needsReview = false; try? context.save() }.tint(.green)
                            }
                    }
                }
            }
        }
        .navigationTitle("Chờ phân loại")
    }
}
