import SwiftUI
import SwiftData

struct SettingsView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Dữ liệu") {
                    NavigationLink { AccountsSettingsView() } label: { Label("Tài khoản", systemImage: "building.columns") }
                    NavigationLink { CategoriesView() } label: { Label("Danh mục", systemImage: "square.grid.2x2") }
                    NavigationLink { TemplatesView() } label: { Label("Mẫu giao dịch", systemImage: "doc.on.doc") }
                }
                Section("Sao lưu") {
                    NavigationLink { BackupView() } label: { Label("Sao lưu & khôi phục", systemImage: "externaldrive") }
                    NavigationLink { BackupPasswordView() } label: { Label("Mật khẩu sao lưu", systemImage: "key") }
                }
                Section("Đồng bộ") {
                    Label("SMS MB / Email Timo (giai đoạn 3)", systemImage: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.secondary)
                }
                Section("Thông tin") {
                    LabeledContent("Phiên bản",
                                   value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?")
                    if let exp = ProvisionInfo.expirationDate() {
                        LabeledContent("Chứng chỉ hết hạn", value: exp.shortVN + " (còn \(ProvisionInfo.daysLeft(until: exp)) ngày)")
                    } else {
                        LabeledContent("Chứng chỉ", value: "Không đọc được")
                    }
                }
            }
            .navigationTitle("Cài đặt")
        }
    }
}

// MARK: - Tài khoản

struct AccountsSettingsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Account.sortOrder) private var accounts: [Account]
    @State private var editing: Account?
    @State private var showNew = false

    var body: some View {
        List {
            ForEach(accounts) { a in
                Button { editing = a } label: {
                    HStack {
                        Image(systemName: a.kind.icon).frame(width: 24)
                        VStack(alignment: .leading) {
                            Text(a.name)
                            Text("\(a.kind.label) · \(a.syncSource.label)\(a.isArchived ? " · Đã ẩn" : "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Money.format(a.balance)).monospacedDigit()
                    }
                }
                .foregroundStyle(.primary)
            }
            .onMove { from, to in
                var arr = accounts
                arr.move(fromOffsets: from, toOffset: to)
                for (i, a) in arr.enumerated() { a.sortOrder = i }
                try? context.save()
            }
        }
        .navigationTitle("Tài khoản")
        .toolbar {
            EditButton()
            Button { showNew = true } label: { Image(systemName: "plus") }
        }
        .sheet(item: $editing) { AccountEditView(account: $0) }
        .sheet(isPresented: $showNew) { AccountEditView(account: nil) }
    }
}

struct AccountEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var allAccounts: [Account]
    let account: Account?

    @State private var name = ""
    @State private var kind = AccountKind.bank
    @State private var opening = 0
    @State private var startDate = Calendar.current.startOfDay(for: .now)
    @State private var sync = SyncSource.manual
    @State private var archived = false
    @State private var canSend = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tên", text: $name)
                    Picker("Loại", selection: $kind) {
                        ForEach(AccountKind.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    MoneyField(title: "Số dư ban đầu", value: $opening, allowNegative: true)
                    DatePicker("Ngày bắt đầu", selection: $startDate, displayedComponents: .date)
                } footer: {
                    Text("Số dư = số dư ban đầu + tổng giao dịch từ ngày bắt đầu.")
                }
                Section {
                    Picker("Nguồn đồng bộ", selection: $sync) {
                        ForEach(SyncSource.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    Toggle("Dùng để chuyển tiền đi (Momo)", isOn: $canSend)
                    Toggle("Ẩn tài khoản", isOn: $archived)
                }
                if let account, !account.txns.isEmpty {
                    Section {
                        Text("Có \(account.txns.count) giao dịch. Ẩn thay vì xoá để giữ lịch sử.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if account != nil {
                    Section {
                        Button("Xoá tài khoản và mọi giao dịch", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(account == nil ? "Thêm tài khoản" : "Sửa tài khoản")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("Xoá vĩnh viễn tài khoản và toàn bộ giao dịch của nó?",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Xoá", role: .destructive) {
                    if let account {
                        for t in account.txns { BillStore.deleteFiles(for: t) }
                        context.delete(account)
                        try? context.save()
                    }
                    dismiss()
                }
            }
            .onAppear {
                guard let a = account else { return }
                name = a.name; kind = a.kind; opening = a.openingBalance; startDate = a.startDate
                sync = a.syncSource; archived = a.isArchived; canSend = a.canSendMoney
            }
        }
    }

    private func save() {
        let a = account ?? Account(name: "", kind: kind, sortOrder: (allAccounts.map(\.sortOrder).max() ?? -1) + 1)
        a.name = name.trimmingCharacters(in: .whitespaces)
        a.kind = kind
        a.openingBalance = opening
        a.startDate = startDate
        a.syncSource = sync
        a.isArchived = archived
        a.canSendMoney = canSend
        if account == nil { context.insert(a) }
        try? context.save()
        dismiss()
    }
}

// MARK: - Danh mục

struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Category.sortOrder) private var categories: [Category]
    @State private var editing: Category?
    @State private var showNew = false

    var body: some View {
        List {
            ForEach(CategoryKind.allCases, id: \.self) { kind in
                Section(kind.label) {
                    ForEach(categories.filter { $0.kind == kind }) { c in
                        Button { editing = c } label: { Label(c.name, systemImage: c.icon) }
                            .foregroundStyle(.primary)
                    }
                    .onDelete { idx in
                        let list = categories.filter { $0.kind == kind }
                        for i in idx { context.delete(list[i]) }
                        try? context.save()
                    }
                }
            }
        }
        .navigationTitle("Danh mục")
        .toolbar { Button { showNew = true } label: { Image(systemName: "plus") } }
        .sheet(item: $editing) { CategoryEditView(category: $0) }
        .sheet(isPresented: $showNew) { CategoryEditView(category: nil) }
    }
}

struct CategoryEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let category: Category?
    @State private var name = ""
    @State private var kind = CategoryKind.expense
    @State private var icon = "tag"

    static let icons = [
        "tag", "fork.knife", "cup.and.saucer", "car", "fuelpump", "bus", "bag", "cart", "doc.text",
        "bolt", "drop", "wifi", "phone", "gamecontroller", "film", "music.note", "cross.case", "pills",
        "book", "graduationcap", "house", "person.2", "pawprint", "gift", "heart", "briefcase",
        "banknote", "creditcard", "airplane", "tshirt", "scissors", "wrench", "plus.circle", "ellipsis.circle",
    ]

    var body: some View {
        NavigationStack {
            Form {
                TextField("Tên", text: $name)
                Picker("Loại", selection: $kind) {
                    ForEach(CategoryKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                    ForEach(Self.icons, id: \.self) { i in
                        Image(systemName: i)
                            .frame(width: 40, height: 40)
                            .background(i == icon ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .onTapGesture { icon = i }
                    }
                }
            }
            .navigationTitle(category == nil ? "Thêm danh mục" : "Sửa danh mục")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        let c = category ?? Category(name: "", kind: kind, icon: icon, sortOrder: 999)
                        c.name = name.trimmingCharacters(in: .whitespaces)
                        c.kind = kind
                        c.icon = icon
                        if category == nil { context.insert(c) }
                        try? context.save()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let c = category else { return }
                name = c.name; kind = c.kind; icon = c.icon
            }
        }
    }
}
