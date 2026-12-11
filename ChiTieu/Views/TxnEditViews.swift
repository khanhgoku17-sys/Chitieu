import SwiftUI
import UIKit
import SwiftData

/// Xem/sửa một giao dịch.
struct TxnDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var txn: Txn
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @State private var showContactPicker = false
    @State private var contactID: UUID?
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                MoneyField(title: "Số tiền (âm = chi)", value: $txn.amount, allowNegative: true)
                DatePicker("Thời gian", selection: $txn.date)
                Picker("Tài khoản", selection: Binding(
                    get: { txn.account?.id },
                    set: { id in txn.account = accounts.first { $0.id == id } })) {
                    ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                }
                Button {
                    contactID = txn.contact?.id
                    showContactPicker = true
                } label: {
                    LabeledContent(txn.amount >= 0 ? "Người gửi" : "Người nhận",
                                   value: txn.contact?.displayName ?? "Chưa chọn")
                }
                .foregroundStyle(.primary)
                Picker("Danh mục", selection: Binding(
                    get: { txn.category?.id },
                    set: { id in txn.category = categories.first { $0.id == id } })) {
                    Text("Không").tag(UUID?.none)
                    ForEach(categories) { c in
                        Label(c.name, systemImage: c.icon).tag(Optional(c.id))
                    }
                }
                TextField("Ghi chú", text: $txn.note, axis: .vertical)
                Toggle("Cần xem lại", isOn: $txn.needsReview)
            }
            Section("Thông tin") {
                LabeledContent("Nguồn", value: txn.source.label)
                if let ref = txn.bankRef { LabeledContent("Mã tham chiếu", value: ref) }
                if txn.isTransfer { Text("Giao dịch chuyển nội bộ — không tính thu/chi").font(.caption) }
                if let raw = txn.rawText {
                    Text(raw).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            Section("Ảnh bill") {
                ForEach(txn.attachments) { a in
                    if let img = UIImage(contentsOfFile: BillStore.url(for: a.fileName).path) {
                        Image(uiImage: img).resizable().scaledToFit()
                            .swipeActions {
                                Button("Xoá ảnh", role: .destructive) {
                                    try? FileManager.default.removeItem(at: BillStore.url(for: a.fileName))
                                    context.delete(a)
                                    try? context.save()
                                }
                            }
                    }
                }
                BillPickerButtons { data in
                    if let name = try? BillStore.save(jpeg: data) {
                        context.insert(Attachment(txn: txn, fileName: name))
                        try? context.save()
                    }
                }
            }
            Section {
                Button("Xoá giao dịch", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle("Giao dịch")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { try? context.save() }
        .sheet(isPresented: $showContactPicker) { ContactPickerSheet(selection: $contactID) }
        .onChange(of: contactID) { _, new in
            txn.contact = new.flatMap { id in (try? context.fetch(FetchDescriptor<Contact>(predicate: #Predicate { $0.id == id })))?.first }
        }
        .confirmationDialog("Xoá giao dịch này?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Xoá", role: .destructive) {
                Ledger.delete(txn, context: context)
                dismiss()
            }
        }
    }
}

/// Điều chỉnh số dư: nhập số dư thật, app sinh giao dịch điều chỉnh bằng phần chênh.
struct AdjustBalanceView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let account: Account
    @State private var actual = 0
    @State private var touched = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Số dư trong app", value: Money.format(account.balance))
                    MoneyField(title: "Số dư thật", value: Binding(
                        get: { actual }, set: { actual = $0; touched = true }), allowNegative: true)
                }
                if touched {
                    let diff = BalanceCalculator.adjustment(current: account.balance, actual: actual)
                    Section {
                        LabeledContent("Chênh lệch") { AmountText(amount: diff) }
                        if diff == 0 { Text("Đã khớp, không cần điều chỉnh.").foregroundStyle(.secondary) }
                    }
                }
                Section("Giao dịch gần đây") {
                    ForEach(account.txns.sorted { $0.date > $1.date }.prefix(10)) { TxnRow(txn: $0) }
                }
            }
            .navigationTitle(account.name)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { actual = account.balance }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Điều chỉnh") { apply() }
                        .disabled(!touched || actual == account.balance)
                }
            }
        }
    }

    private func apply() {
        let diff = BalanceCalculator.adjustment(current: account.balance, actual: actual)
        guard diff != 0 else { return }
        context.insert(Txn(account: account, amount: diff, note: "Điều chỉnh số dư", source: .adjustment))
        try? context.save()
        dismiss()
    }
}

/// Chuyển tiền giữa 2 tài khoản của tôi (không tính thu/chi).
struct TransferView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Account> { !$0.isArchived }, sort: \Account.sortOrder)
    private var accounts: [Account]
    @State private var fromID: UUID?
    @State private var toID: UUID?
    @State private var amount = 0
    @State private var note = ""
    @State private var date = Date.now

    var body: some View {
        NavigationStack {
            Form {
                Picker("Từ", selection: $fromID) {
                    Text("Chọn").tag(UUID?.none)
                    ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                }
                Picker("Đến", selection: $toID) {
                    Text("Chọn").tag(UUID?.none)
                    ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                }
                MoneyField(title: "Số tiền", value: $amount)
                DatePicker("Thời gian", selection: $date)
                TextField("Ghi chú", text: $note)
            }
            .navigationTitle("Chuyển nội bộ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save() }
                        .disabled(amount <= 0 || fromID == nil || toID == nil || fromID == toID)
                }
            }
        }
    }

    private func save() {
        guard let from = accounts.first(where: { $0.id == fromID }),
              let to = accounts.first(where: { $0.id == toID }), from.id != to.id, amount > 0 else { return }
        let tid = UUID()
        let text = note.isEmpty ? "Chuyển \(from.name) → \(to.name)" : note
        context.insert(Txn(account: from, date: date, amount: -amount, note: text, source: .transfer, transferID: tid))
        context.insert(Txn(account: to, date: date, amount: amount, note: text, source: .transfer, transferID: tid))
        try? context.save()
        dismiss()
    }
}
