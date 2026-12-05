import SwiftUI
import SwiftData

struct ContactsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Contact.name) private var contacts: [Contact]
    @State private var search = ""
    @State private var editing: Contact?
    @State private var showNew = false

    private var filtered: [Contact] {
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return contacts }
        return contacts.filter { $0.name.localizedStandardContains(q) || $0.nickname.localizedStandardContains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { c in
                    Button { editing = c } label: {
                        let totals = c.debtTotals
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.displayName)
                                if !c.bankAccountNumber.isEmpty {
                                    Text((BankList.name(forBIN: c.bankBIN) ?? c.bankBIN) + " · " + c.bankAccountNumber)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                if totals.iOwe > 0 {
                                    Text("Tôi nợ " + Money.format(totals.iOwe)).font(.caption).foregroundStyle(.red)
                                }
                                if totals.owedToMe > 0 {
                                    Text("Nợ tôi " + Money.format(totals.owedToMe)).font(.caption).foregroundStyle(.green)
                                }
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { idx in
                    for i in idx { context.delete(filtered[i]) }
                    try? context.save()
                }
            }
            .overlay {
                if contacts.isEmpty {
                    ContentUnavailableView("Chưa có người quen", systemImage: "person.2",
                                           description: Text("Bấm + để thêm"))
                }
            }
            .searchable(text: $search, prompt: "Tìm tên hoặc biệt danh")
            .navigationTitle("Danh bạ")
            .toolbar {
                Button { showNew = true } label: { Image(systemName: "plus") }
            }
            .sheet(item: $editing) { ContactEditView(contact: $0) }
            .sheet(isPresented: $showNew) { ContactEditView(contact: nil) }
        }
    }
}

struct ContactEditView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let contact: Contact?

    @State private var name = ""
    @State private var nickname = ""
    @State private var bin = ""
    @State private var accountNumber = ""
    @State private var holder = ""
    @State private var momo = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tên", text: $name)
                    TextField("Biệt danh", text: $nickname)
                }
                Section("Ngân hàng (để tạo VietQR)") {
                    Picker("Ngân hàng", selection: $bin) {
                        Text("Chưa chọn").tag("")
                        ForEach(BankList.all) { Text($0.shortName).tag($0.bin) }
                        if !bin.isEmpty && BankList.name(forBIN: bin) == nil {
                            Text("BIN \(bin)").tag(bin)
                        }
                    }
                    TextField("Mã BIN (nếu không có trong danh sách)", text: $bin)
                        .keyboardType(.numberPad)
                    TextField("Số tài khoản", text: $accountNumber)
                        .keyboardType(.numberPad)
                    TextField("Tên chủ tài khoản", text: $holder)
                        .textInputAutocapitalization(.characters)
                }
                Section("Momo") {
                    TextField("SĐT Momo", text: $momo).keyboardType(.phonePad)
                }
            }
            .navigationTitle(contact == nil ? "Thêm người" : "Sửa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                guard let c = contact else { return }
                name = c.name; nickname = c.nickname; bin = c.bankBIN
                accountNumber = c.bankAccountNumber; holder = c.bankAccountHolder; momo = c.momoPhone
            }
        }
    }

    private func save() {
        let c = contact ?? Contact(name: "")
        c.name = name.trimmingCharacters(in: .whitespaces)
        c.nickname = nickname.trimmingCharacters(in: .whitespaces)
        c.bankBIN = bin.filter(\.isASCIIDigit)
        c.bankAccountNumber = accountNumber.filter { !$0.isWhitespace }
        c.bankAccountHolder = holder.trimmingCharacters(in: .whitespaces)
        c.momoPhone = momo.filter(\.isASCIIDigit)
        if contact == nil { context.insert(c) }
        try? context.save()
        dismiss()
    }
}

/// Giai đoạn 2 sẽ thêm luồng trả nợ Momo/VietQR. Hiện chỉ xem danh sách.
struct DebtsView: View {
    @Query(filter: #Predicate<Debt> { $0.statusRaw == "open" }, sort: \Debt.createdAt, order: .reverse)
    private var debts: [Debt]

    var body: some View {
        NavigationStack {
            List {
                Section("Tôi nợ") { rows(.iOwe) }
                Section("Nợ tôi") { rows(.owedToMe) }
            }
            .overlay {
                if debts.isEmpty {
                    ContentUnavailableView("Công nợ", systemImage: "arrow.left.arrow.right",
                                           description: Text("Quản lý công nợ và trả nợ qua Momo sẽ có ở giai đoạn 2."))
                }
            }
            .navigationTitle("Công nợ")
        }
    }

    @ViewBuilder private func rows(_ dir: DebtDirection) -> some View {
        ForEach(debts.filter { $0.direction == dir }) { d in
            HStack {
                VStack(alignment: .leading) {
                    Text(d.contact?.displayName ?? "?")
                    if !d.note.isEmpty { Text(d.note).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(Money.format(d.remaining)).monospacedDigit()
            }
        }
    }
}
