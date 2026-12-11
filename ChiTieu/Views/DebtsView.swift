import SwiftUI
import SwiftData

/// Hai danh sách công nợ. "Tôi nợ": chạm để trả qua Momo. "Nợ tôi": tick để thu, vuốt để xoá.
struct DebtsView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Debt> { $0.statusRaw == "open" }, sort: \Debt.createdAt, order: .reverse)
    private var debts: [Debt]
    @Query(filter: #Predicate<Account> { !$0.isArchived }, sort: \Account.sortOrder)
    private var accounts: [Account]

    @State private var paying: PayRequest?
    @State private var editing: Debt?
    @State private var showNew = false
    @State private var collecting: Debt?
    @State private var partial: Debt?

    var body: some View {
        NavigationStack {
            List {
                section(.iOwe)
                section(.owedToMe)
            }
            .overlay {
                if debts.isEmpty {
                    ContentUnavailableView("Chưa có khoản nợ", systemImage: "arrow.left.arrow.right",
                                           description: Text("Bấm + để thêm"))
                }
            }
            .navigationTitle("Công nợ")
            .toolbar {
                Button { showNew = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Thêm khoản nợ")
            }
            .sheet(item: $paying) { PayView(request: $0) }
            .sheet(item: $editing) { DebtEditView(debt: $0) }
            .sheet(isPresented: $showNew) { DebtEditView(debt: nil) }
            .sheet(item: $partial) { SettleView(debt: $0) }
            .confirmationDialog("Tiền vào tài khoản nào?",
                                isPresented: Binding(get: { collecting != nil }, set: { if !$0 { collecting = nil } }),
                                titleVisibility: .visible,
                                presenting: collecting) { debt in
                ForEach(accounts) { account in
                    Button(account.name) {
                        Ledger.settle(debt, amount: debt.remaining, account: account, context: context)
                    }
                }
            } message: { debt in
                Text("Thu \(Money.format(debt.remaining)) từ \(debt.contact?.displayName ?? "?")")
            }
        }
    }

    @ViewBuilder
    private func section(_ direction: DebtDirection) -> some View {
        let list = debts.filter { $0.direction == direction }
        if !list.isEmpty {
            Section {
                ForEach(list) { debt in row(debt) }
            } header: {
                HStack {
                    Text(direction.label)
                    Spacer()
                    Text(Money.format(list.reduce(0) { $0 + $1.remaining }))
                }
            }
        }
    }

    private func row(_ debt: Debt) -> some View {
        HStack(spacing: 12) {
            if debt.direction == .owedToMe {
                Button { collecting = debt } label: {
                    Image(systemName: "circle").font(.title2)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Đã thu")
            }
            Button {
                if debt.direction == .iOwe { paying = PayRequest(debt: debt) } else { editing = debt }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(debt.contact?.displayName ?? "Không rõ người")
                        Text(subtitle(debt)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(Money.format(debt.remaining))
                        .monospacedDigit()
                        .foregroundStyle(debt.direction == .iOwe ? Color.red : Color.green)
                    if debt.direction == .iOwe {
                        Image(systemName: "paperplane.fill").foregroundStyle(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.primary)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Xoá", role: .destructive) {
                debt.status = .deleted
                try? context.save()
            }
            Button("Sửa") { editing = debt }.tint(.gray)
        }
        .swipeActions(edge: .leading) {
            Button("Một phần") { partial = debt }.tint(.blue)
        }
    }

    private func subtitle(_ debt: Debt) -> String {
        var parts: [String] = []
        if !debt.note.isEmpty { parts.append(debt.note) }
        if debt.paid > 0 { parts.append("đã trả " + Money.format(debt.paid)) }
        if let due = debt.dueDate { parts.append("hạn " + due.shortVN) }
        return parts.isEmpty ? debt.createdAt.shortVN : parts.joined(separator: " · ")
    }
}

/// Thêm / sửa khoản nợ.
struct DebtEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Contact.name) private var contacts: [Contact]
    private let debt: Debt?

    @State private var direction: DebtDirection
    @State private var contactID: UUID?
    @State private var amount: Int
    @State private var note: String
    @State private var hasDue: Bool
    @State private var due: Date
    @State private var showPicker = false

    init(debt: Debt?) {
        self.debt = debt
        _direction = State(initialValue: debt?.direction ?? .iOwe)
        _contactID = State(initialValue: debt?.contact?.id)
        _amount = State(initialValue: debt?.amount ?? 0)
        _note = State(initialValue: debt?.note ?? "")
        _hasDue = State(initialValue: debt?.dueDate != nil)
        _due = State(initialValue: debt?.dueDate ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Hướng", selection: $direction) {
                    ForEach(DebtDirection.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Button { showPicker = true } label: {
                    LabeledContent("Người", value: contacts.first { $0.id == contactID }?.displayName ?? "Chọn người")
                }
                .foregroundStyle(.primary)
                MoneyField(title: "Số tiền", value: $amount)
                TextField("Ghi chú (dùng làm nội dung chuyển khoản)", text: $note)
                Toggle("Có hạn trả", isOn: $hasDue)
                if hasDue { DatePicker("Hạn", selection: $due, displayedComponents: .date) }
            }
            .navigationTitle(debt == nil ? "Thêm khoản nợ" : "Sửa khoản nợ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save() }.disabled(amount <= 0 || contactID == nil)
                }
            }
            .sheet(isPresented: $showPicker) { ContactPickerSheet(selection: $contactID) }
        }
    }

    private func save() {
        let contact = contacts.first { $0.id == contactID }
        let target = debt ?? Debt(direction: direction, contact: nil, amount: amount)
        if debt == nil { context.insert(target) }
        target.direction = direction
        target.contact = contact
        target.amount = amount
        target.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        target.dueDate = hasDue ? due : nil
        target.status = target.remaining == 0 ? .settled : .open
        try? context.save()
        dismiss()
    }
}

/// Trả / thu một phần bằng tay (không qua Momo).
struct SettleView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Account> { !$0.isArchived }, sort: \Account.sortOrder)
    private var accounts: [Account]
    private let debt: Debt
    @State private var amount: Int
    @State private var accountID: UUID?

    init(debt: Debt) {
        self.debt = debt
        _amount = State(initialValue: debt.remaining)
    }

    var body: some View {
        NavigationStack {
            Form {
                LabeledContent("Còn lại", value: Money.format(debt.remaining))
                MoneyField(title: "Số tiền", value: $amount)
                Picker("Tài khoản", selection: $accountID) {
                    Text("Chọn").tag(UUID?.none)
                    ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                }
            }
            .navigationTitle(debt.direction == .iOwe ? "Đã trả (ghi tay)" : "Đã thu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        if let account = accounts.first(where: { $0.id == accountID }) {
                            Ledger.settle(debt, amount: amount, account: account, context: context)
                        }
                        dismiss()
                    }
                    .disabled(amount <= 0 || amount > debt.remaining || accountID == nil)
                }
            }
        }
    }
}
