import SwiftUI
import SwiftData
import UniformTypeIdentifiers

extension UTType {
    static let chitieuBackup = UTType(exportedAs: "com.quanly.chitieu.backup")
}

struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.chitieuBackup]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupView: View {
    @Environment(\.modelContext) private var context
    @AppStorage(PrefKey.lastBackupDate) private var lastBackup: Double = 0
    @State private var range = BackupRange.all
    @State private var includeBills = true
    @State private var exportDoc: BackupFile?
    @State private var exportName = ""
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var importData: Data?
    @State private var restorePassword = ""
    @State private var showPasswordPrompt = false
    @State private var loaded: LoadedBackup?
    @State private var message: String?
    @State private var busy = false

    struct LoadedBackup: Identifiable {
        let id = UUID()
        let payload: BackupPayload
        let bills: [String: Data]
        let password: String
        var preview: BackupPreview { BackupPreview(payload: payload, billCount: bills.count) }
    }

    private var hasPassword: Bool { KeychainStore.get(KeychainStore.backupPasswordKey) != nil }

    var body: some View {
        Form {
            Section {
                Picker("Khoảng", selection: $range) {
                    ForEach(BackupRange.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Kèm ảnh bill", isOn: $includeBills)
                Button {
                    createBackup()
                } label: {
                    Label("Tạo bản sao lưu…", systemImage: "square.and.arrow.up")
                }
                .disabled(busy || !hasPassword)
                if !hasPassword {
                    NavigationLink("Đặt mật khẩu sao lưu trước") { BackupPasswordView() }
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("Sao lưu")
            } footer: {
                Text("Luôn kèm: số dư đầu kỳ từng tài khoản tại ngày bắt đầu khoảng, mọi khoản nợ còn mở, toàn bộ danh bạ, danh mục, mẫu. Lần gần nhất: \(lastBackup == 0 ? "chưa có" : Date(timeIntervalSince1970: lastBackup).shortVN).")
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    Label("Khôi phục từ file…", systemImage: "square.and.arrow.down")
                }
                .disabled(busy)
            } header: {
                Text("Khôi phục")
            } footer: {
                Text("Thay thế: xoá dữ liệu hiện tại (app tự sao lưu toàn bộ trước). Gộp: chỉ thêm những gì chưa có (theo id).")
            }

            AutoBackupSection()

            if busy { Section { HStack { ProgressView(); Text("Đang xử lý…") } } }
        }
        .navigationTitle("Sao lưu & khôi phục")
        .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .chitieuBackup,
                      defaultFilename: exportName) { result in
            switch result {
            case .success:
                lastBackup = Date.now.timeIntervalSince1970
                message = "Đã lưu bản sao lưu."
            case .failure(let e):
                message = "Lỗi lưu file: \(e.localizedDescription)"
            }
            exportDoc = nil
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.chitieuBackup, .data]) { result in
            switch result {
            case .success(let url):
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do {
                    importData = try Data(contentsOf: url)
                    restorePassword = KeychainStore.get(KeychainStore.backupPasswordKey) ?? ""
                    showPasswordPrompt = true
                } catch {
                    message = "Không đọc được file: \(error.localizedDescription)"
                }
            case .failure(let e):
                message = e.localizedDescription
            }
        }
        .alert("Mật khẩu của bản sao lưu", isPresented: $showPasswordPrompt) {
            SecureField("Mật khẩu", text: $restorePassword)
            Button("Huỷ", role: .cancel) { importData = nil }
            Button("Mở") { openBackup() }
        }
        .sheet(item: $loaded) { l in RestorePreviewSheet(loaded: l) { lb, mode in restore(lb, mode: mode) } }
        .alert("Thông báo", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func createBackup() {
        guard let pw = KeychainStore.get(KeychainStore.backupPasswordKey) else { message = BackupError.noPassword.localizedDescription; return }
        busy = true
        defer { busy = false }
        do {
            let data = try BackupService.makeBackup(context: context, range: range, includeBills: includeBills, password: pw)
            exportDoc = BackupFile(data: data)
            exportName = BackupService.fileName()
            showExporter = true
        } catch {
            message = "Lỗi sao lưu: \(error.localizedDescription)"
        }
    }

    private func openBackup() {
        guard let data = importData else { return }
        busy = true
        defer { busy = false; importData = nil }
        do {
            let r = try BackupService.unpack(data, password: restorePassword)
            loaded = LoadedBackup(payload: r.payload, bills: r.bills, password: restorePassword)
        } catch {
            message = error.localizedDescription
        }
    }

    private func restore(_ l: LoadedBackup, mode: RestoreMode) {
        busy = true
        defer { busy = false }
        do {
            var note = ""
            if mode == .replace {
                let pw = KeychainStore.get(KeychainStore.backupPasswordKey) ?? l.password
                let url = try BackupService.safetyBackup(context: context, password: pw)
                note = "\nBản an toàn: Tệp › Chi Tiêu › AutoBackups › \(url.lastPathComponent)"
            }
            try BackupService.restore(l.payload, bills: l.bills, mode: mode, context: context)
            loaded = nil
            message = (mode == .replace ? "Đã thay thế dữ liệu." : "Đã gộp dữ liệu.") + note
        } catch {
            message = "Lỗi khôi phục: \(error.localizedDescription)"
        }
    }
}

struct RestorePreviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let loaded: BackupView.LoadedBackup
    let onRestore: (BackupView.LoadedBackup, RestoreMode) -> Void
    @State private var confirmReplace = false

    var body: some View {
        let p = loaded.preview
        NavigationStack {
            Form {
                Section("Bản sao lưu") {
                    LabeledContent("Tạo lúc", value: p.createdAt.shortVN + " " + p.createdAt.timeVN)
                    LabeledContent("Khoảng", value: p.rangeStart.map { "Từ " + $0.shortVN } ?? "Toàn bộ")
                    LabeledContent("Số giao dịch", value: "\(p.txnCount)")
                    if let f = p.firstDate, let l = p.lastDate {
                        LabeledContent("Từ ngày", value: f.shortVN + " → " + l.shortVN)
                    }
                    LabeledContent("Ảnh bill", value: "\(p.billCount)")
                    LabeledContent("Danh bạ", value: "\(p.contactCount)")
                    LabeledContent("Nợ còn mở", value: "\(p.openDebtCount)")
                }
                Section("Số dư sau khôi phục") {
                    ForEach(Array(p.balances.enumerated()), id: \.offset) { item in
                        LabeledContent(item.element.name, value: Money.format(item.element.balance))
                    }
                }
                Section {
                    Button("Gộp vào dữ liệu hiện tại") { onRestore(loaded, .merge) }
                    Button("Thay thế toàn bộ", role: .destructive) { confirmReplace = true }
                }
            }
            .navigationTitle("Xem trước")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } } }
            .confirmationDialog("Xoá dữ liệu hiện tại và thay bằng bản sao lưu? App sẽ tự sao lưu toàn bộ trước.",
                                isPresented: $confirmReplace, titleVisibility: .visible) {
                Button("Thay thế", role: .destructive) { onRestore(loaded, .replace) }
            }
        }
    }
}

struct BackupPasswordView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var pw1 = ""
    @State private var pw2 = ""
    @State private var wroteDown = false
    @State private var saved = false
    @State private var error: String?
    private let exists = KeychainStore.get(KeychainStore.backupPasswordKey) != nil

    var body: some View {
        Form {
            Section {
                SecureField("Mật khẩu mới (≥ 8 ký tự)", text: $pw1)
                SecureField("Nhập lại", text: $pw2)
            } header: {
                Text(exists ? "Đổi mật khẩu sao lưu" : "Đặt mật khẩu sao lưu")
            } footer: {
                Text("Mật khẩu dùng để mã hoá file sao lưu (AES-256). QUÊN MẬT KHẨU LÀ MẤT DỮ LIỆU SAO LƯU, không có cách lấy lại. Hãy ghi ra giấy hoặc lưu vào trình quản lý mật khẩu. Bản sao lưu cũ vẫn mở bằng mật khẩu cũ.")
            }
            Section {
                Toggle("Tôi đã ghi lại mật khẩu ở nơi an toàn", isOn: $wroteDown)
                Button("Lưu mật khẩu") { save() }
                    .disabled(pw1.count < 8 || pw1 != pw2 || !wroteDown)
            }
            if let error { Text(error).foregroundStyle(.red) }
            if saved { Text("Đã lưu mật khẩu vào Keychain.").foregroundStyle(.green) }
        }
        .navigationTitle("Mật khẩu sao lưu")
    }

    private func save() {
        do {
            try KeychainStore.set(pw1, for: KeychainStore.backupPasswordKey)
            saved = true; error = nil; pw1 = ""; pw2 = ""; wroteDown = false
        } catch {
            self.error = "Không lưu được: \(error.localizedDescription)"
        }
    }
}
