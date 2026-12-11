import SwiftUI
import SwiftData

/// Ghi giao dịch nhanh: số tiền (bàn phím số) → tài khoản → người → ghi chú/danh mục tuỳ chọn.
struct AddTxnView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Account> { !$0.isArchived }, sort: \Account.sortOrder)
    private var accounts: [Account]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query(sort: \Contact.name) private var contacts: [Contact]
    @Query(sort: \Txn.date, order: .reverse) private var recentTxns: [Txn]
    @Query(sort: \Template.sortOrder) private var templates: [Template]
    @AppStorage(PrefKey.lastAccountID) private var lastAccountID = ""

    @State private var isExpense = true
    @State private var amount = 0
    @State private var accountID: UUID?
    @State private var contactID: UUID?
    @State private var categoryID: UUID?
    @State private var note = ""
    @State private var date = Date.now
    @State private var showDetails = false
    @State private var showContactPicker = false
    @State private var bills: [Data] = []
    @State private var usedTemplate = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !templates.isEmpty {
                        chipRow("Mẫu") {
                            ForEach(templates) { t in
                                Chip(title: t.name, icon: "doc.on.doc", selected: false) { apply(t) }
                            }
                        }
                    }

                    Picker("Loại", selection: $isExpense) {
                        Text("Chi").tag(true)
                        Text("Thu").tag(false)
                    }
                    .pickerStyle(.segmented)

                    Text((isExpense ? "−" : "+") + Money.grouped(amount) + " đ")
                        .font(.system(size: 40, weight: .bold).monospacedDigit())
                        .foregroundStyle(isExpense ? Color.red : Color.green)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .lineLimit(1).minimumScaleFactor(0.5)

                    chipRow("Tài khoản") {
                        ForEach(accounts) { a in
                            Chip(title: a.name, icon: a.kind.icon, selected: a.id == accountID) { accountID = a.id }
                        }
                    }

                    chipRow(isExpense ? "Người nhận" : "Người gửi") {
                        ForEach(suggestedContacts) { c in
                            Chip(title: c.displayName, selected: c.id == contactID) {
                                contactID = (contactID == c.id) ? nil : c.id
                            }
                        }
                        Chip(title: "Khác…", icon: "person.badge.plus", selected: false) { showContactPicker = true }
                    }

                    chipRow("Danh mục") {
                        ForEach(categories.filter { $0.kind == (isExpense ? .expense : .income) }) { c in
                            Chip(title: c.name, icon: c.icon, selected: c.id == categoryID) {
                                categoryID = (categoryID == c.id) ? nil : c.id
                            }
                        }
                    }

                    TextField("Ghi chú", text: $note)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        BillPickerButtons { bills.append($0) }
                        Spacer()
                        if !bills.isEmpty {
                            Button("\(bills.count) ảnh ✕") { bills = [] }.font(.caption)
                        }
                    }

                    DisclosureGroup("Ngày giờ", isExpanded: $showDetails) {
                        DatePicker("Thời gian", selection: $date)
                    }

                    NumberPad(value: $amount)
                }
                .padding()
            }
            .navigationTitle("Ghi giao dịch")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save() }.bold().disabled(amount == 0 || accountID == nil)
                }
            }
            .sheet(isPresented: $showContactPicker) {
                ContactPickerSheet(selection: $contactID)
            }
            .onAppear {
                if accountID == nil {
                    accountID = accounts.first { $0.id.uuidString == lastAccountID }?.id ?? accounts.first?.id
                }
            }
        }
    }

    /// Người gần đây (theo giao dịch mới nhất) + người đang chọn.
    private var suggestedContacts: [Contact] {
        var seen = Set<UUID>()
        var result: [Contact] = []
        if let contactID, let c = contacts.first(where: { $0.id == contactID }) {
            result.append(c); seen.insert(c.id)
        }
        for t in recentTxns.prefix(200) {
            guard let c = t.contact, !seen.contains(c.id) else { continue }
            seen.insert(c.id); result.append(c)
            if result.count >= 8 { break }
        }
        return result
    }

    @ViewBuilder
    private func chipRow<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { content() }
            }
        }
    }

    private func apply(_ t: Template) {
        if let a = t.amount {
            amount = abs(a)
            isExpense = a < 0
        }
        if let id = t.accountID, accounts.contains(where: { $0.id == id }) { accountID = id }
        contactID = t.contactID
        categoryID = t.categoryID
        note = t.note
        usedTemplate = true
    }

    private func save() {
        guard let account = accounts.first(where: { $0.id == accountID }), amount > 0 else { return }
        let txn = Txn(account: account, date: date, amount: isExpense ? -amount : amount,
                      contact: contacts.first { $0.id == contactID },
                      note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                      category: categories.first { $0.id == categoryID },
                      source: usedTemplate ? .template : .manual)
        context.insert(txn)
        for data in bills {
            if let name = try? BillStore.save(jpeg: data) {
                context.insert(Attachment(txn: txn, fileName: name))
            }
        }
        try? context.save()
        lastAccountID = account.id.uuidString
        dismiss()
    }
}

/// Chọn người trong danh bạ, hoặc thêm nhanh người mới.
struct ContactPickerSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Contact.name) private var contacts: [Contact]
    @Binding var selection: UUID?
    @State private var search = ""

    private var filtered: [Contact] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return contacts }
        return contacts.filter { $0.name.localizedStandardContains(q) || $0.nickname.localizedStandardContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if !search.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button {
                        let c = Contact(name: search.trimmingCharacters(in: .whitespaces))
                        context.insert(c)
                        try? context.save()
                        selection = c.id
                        dismiss()
                    } label: {
                        Label("Thêm \"\(search)\"", systemImage: "plus.circle")
                    }
                }
                ForEach(filtered) { c in
                    Button {
                        selection = c.id
                        dismiss()
                    } label: {
                        HStack {
                            Text(c.displayName)
                            Spacer()
                            if c.id == selection { Image(systemName: "checkmark") }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Tìm hoặc thêm người")
            .navigationTitle("Chọn người")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } }
                if selection != nil {
                    ToolbarItem(placement: .destructiveAction) { Button("Bỏ chọn") { selection = nil; dismiss() } }
                }
            }
        }
    }
}
