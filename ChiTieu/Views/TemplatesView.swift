import SwiftUI
import SwiftData

/// Danh sách mẫu giao dịch.
struct TemplatesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Template.sortOrder) private var templates: [Template]
    @State private var editing: Template?
    @State private var showNew = false

    var body: some View {
        List {
            ForEach(templates) { t in
                Button { editing = t } label: {
                    HStack {
                        Text(t.name)
                        Spacer()
                        if let amount = t.amount { AmountText(amount: amount) }
                    }
                }
                .foregroundStyle(.primary)
            }
            .onDelete { idx in
                for i in idx { context.delete(templates[i]) }
                try? context.save()
            }
        }
        .overlay {
            if templates.isEmpty {
                ContentUnavailableView("Chưa có mẫu", systemImage: "doc.on.doc",
                                       description: Text("Mẫu giúp ghi các khoản lặp lại chỉ với 2 chạm"))
            }
        }
        .navigationTitle("Mẫu giao dịch")
        .toolbar { Button { showNew = true } label: { Image(systemName: "plus") } }
        .sheet(item: $editing) { TemplateEditView(template: $0) }
        .sheet(isPresented: $showNew) { TemplateEditView(template: nil) }
    }
}

struct TemplateEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<Account> { !$0.isArchived }, sort: \Account.sortOrder)
    private var accounts: [Account]
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @Query(sort: \Contact.name) private var contacts: [Contact]
    @Query private var allTemplates: [Template]
    private let template: Template?

    @State private var name: String
    @State private var isExpense: Bool
    @State private var amount: Int
    @State private var accountID: UUID?
    @State private var contactID: UUID?
    @State private var categoryID: UUID?
    @State private var note: String
    @State private var showPicker = false

    init(template: Template?) {
        self.template = template
        _name = State(initialValue: template?.name ?? "")
        _isExpense = State(initialValue: (template?.amount ?? -1) <= 0)
        _amount = State(initialValue: abs(template?.amount ?? 0))
        _accountID = State(initialValue: template?.accountID)
        _contactID = State(initialValue: template?.contactID)
        _categoryID = State(initialValue: template?.categoryID)
        _note = State(initialValue: template?.note ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Tên mẫu", text: $name)
                Picker("Loại", selection: $isExpense) {
                    Text("Chi").tag(true)
                    Text("Thu").tag(false)
                }
                .pickerStyle(.segmented)
                MoneyField(title: "Số tiền (bỏ trống nếu thay đổi)", value: $amount)
                Picker("Tài khoản", selection: $accountID) {
                    Text("Không cố định").tag(UUID?.none)
                    ForEach(accounts) { Text($0.name).tag(Optional($0.id)) }
                }
                Button { showPicker = true } label: {
                    LabeledContent("Người", value: contacts.first { $0.id == contactID }?.displayName ?? "Không")
                }
                .foregroundStyle(.primary)
                Picker("Danh mục", selection: $categoryID) {
                    Text("Không").tag(UUID?.none)
                    ForEach(categories) { Text($0.name).tag(Optional($0.id)) }
                }
                TextField("Ghi chú", text: $note)
            }
            .navigationTitle(template == nil ? "Thêm mẫu" : "Sửa mẫu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $showPicker) { ContactPickerSheet(selection: $contactID) }
        }
    }

    private func save() {
        let target = template ?? Template(name: "", sortOrder: (allTemplates.map(\.sortOrder).max() ?? -1) + 1)
        if template == nil { context.insert(target) }
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.amount = amount == 0 ? nil : (isExpense ? -amount : amount)
        target.accountID = accountID
        target.contactID = contactID
        target.categoryID = categoryID
        target.note = note
        try? context.save()
        dismiss()
    }
}
