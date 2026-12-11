import SwiftUI
import SwiftData
import UIKit

/// Yêu cầu mở màn hình chuyển tiền (có thể gắn với một khoản nợ hoặc một người).
struct PayRequest: Identifiable {
    let id = UUID()
    var debt: Debt? = nil
    var contact: Contact? = nil
}

/// Chuyển tiền qua Momo: tạo VietQR -> lưu album "QR Tạm" -> mở Shortcut "MoMo Quet".
struct PayView: View {
    static let shortcutURL = URL(string: "shortcuts://run-shortcut?name=MoMo%20Quet")!

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.modelContext) private var context
    @Query(sort: \Contact.name) private var contacts: [Contact]
    private let debt: Debt?

    @State private var contactID: UUID?
    @State private var amount: Int
    @State private var note: String
    @State private var showPicker = false
    @State private var editingContact: Contact?
    @State private var error: String?
    @State private var busy = false
    @State private var scannedNew: VietQR.Info?
    @State private var newName = ""

    init(request: PayRequest) {
        debt = request.debt
        _contactID = State(initialValue: request.debt?.contact?.id ?? request.contact?.id)
        _amount = State(initialValue: request.debt?.remaining ?? 0)
        _note = State(initialValue: request.debt?.note ?? "")
    }

    private var contact: Contact? { contacts.first { $0.id == contactID } }

    private var qrText: String? {
        guard let contact, amount > 0 else { return nil }
        return VietQR.payload(bin: contact.bankBIN, accountNumber: contact.bankAccountNumber,
                              amount: amount, message: note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Người nhận") {
                    BankQRButtons { use($0) }
                    Button {
                        showPicker = true
                    } label: {
                        LabeledContent("Người", value: contact?.displayName ?? "Chọn người")
                    }
                    .foregroundStyle(.primary)
                    .disabled(debt?.contact != nil)
                    if let contact {
                        if contact.bankAccountNumber.isEmpty || contact.bankBIN.isEmpty {
                            Text("Chưa có ngân hàng / số tài khoản để tạo QR.")
                                .font(.caption).foregroundStyle(.orange)
                        } else {
                            LabeledContent(BankList.name(forBIN: contact.bankBIN) ?? contact.bankBIN,
                                           value: contact.bankAccountNumber)
                        }
                        Button("Sửa thông tin người nhận") { editingContact = contact }
                    }
                }
                Section("Số tiền") {
                    MoneyField(title: "Số tiền", value: $amount)
                    TextField("Nội dung", text: $note)
                }
                if let qrText, let image = QRImage.make(qrText) {
                    Section {
                        Image(uiImage: image)
                            .resizable().interpolation(.none).scaledToFit()
                            .frame(maxWidth: 220)
                            .frame(maxWidth: .infinity)
                    }
                }
                Section {
                    Button {
                        pay()
                    } label: {
                        Label("Chuyển qua Momo", systemImage: "paperplane.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(qrText == nil || busy)
                } footer: {
                    Text("App lưu mã QR vào album \"QR Tạm\" rồi mở Shortcut \"MoMo Quet\". Chọn ảnh QR mới nhất trong Momo. Quay lại app để xác nhận đã chuyển.")
                }
            }
            .navigationTitle(debt == nil ? "Chuyển tiền" : "Trả nợ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
            .sheet(isPresented: $showPicker) { ContactPickerSheet(selection: $contactID) }
            .sheet(item: $editingContact) { ContactEditView(contact: $0) }
            .alert("Tên người nhận", isPresented: Binding(get: { scannedNew != nil }, set: { if !$0 { scannedNew = nil } }),
                   presenting: scannedNew) { info in
                TextField("Tên", text: $newName)
                Button("Lưu vào danh bạ") { addContact(info) }
                Button("Huỷ", role: .cancel) {}
            } message: { info in
                Text("\(BankList.name(forBIN: info.bin) ?? info.bin) · \(info.accountNumber)")
            }
            .alert("Không chuyển được", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: {
                Text(error ?? "")
            }
        }
    }

    /// Điền thông tin từ mã QR: người đã có thì chọn luôn, người mới thì hỏi tên.
    private func use(_ info: VietQR.Info) {
        if amount == 0, let value = info.amount { amount = value }
        if note.isEmpty { note = info.message }
        if let target = debt?.contact {
            target.bankBIN = info.bin
            target.bankAccountNumber = info.accountNumber
            try? context.save()
        } else if let existing = contacts.first(where: {
            $0.bankBIN == info.bin && $0.bankAccountNumber == info.accountNumber
        }) {
            contactID = existing.id
        } else {
            newName = info.name
            scannedNew = info
        }
    }

    private func addContact(_ info: VietQR.Info) {
        let typed = newName.trimmingCharacters(in: .whitespaces)
        let contact = Contact(name: typed.isEmpty ? "TK \(info.accountNumber)" : typed,
                              bankBIN: info.bin, bankAccountNumber: info.accountNumber)
        context.insert(contact)
        try? context.save()
        contactID = contact.id
    }

    private func pay() {
        guard let qrText, let contact, let png = QRImage.make(qrText)?.pngData() else { return }
        let pending = PendingPayment(amount: amount, note: note, contactID: contact.id,
                                     debtID: debt?.id, recipientName: contact.displayName)
        busy = true
        Task {
            defer { busy = false }
            do {
                try await QRAlbum.save(pngData: png)
            } catch {
                self.error = error.localizedDescription
                return
            }
            pending.save()
            openURL(Self.shortcutURL) { accepted in
                Task { @MainActor in
                    if accepted {
                        dismiss()
                    } else {
                        PendingPayment.clear()
                        self.error = "Không mở được app Phím tắt. Hãy tạo Shortcut tên \"MoMo Quet\"."
                    }
                }
            }
        }
    }
}
