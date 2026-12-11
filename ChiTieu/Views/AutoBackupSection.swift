import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct AutoBackupSection: View {
    @Environment(\.modelContext) private var context
    @State private var folderName: String?
    @State private var showPicker = false
    @State private var error: String?

    var body: some View {
        Section {
            if let folderName {
                LabeledContent("Thư mục", value: folderName)
            }
            Button(folderName == nil ? "Chọn thư mục sao lưu…" : "Đổi thư mục…") { showPicker = true }
                .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
                    do {
                        try AutoBackup.setFolder(result.get())
                        AutoBackup.runIfNeeded(context: context)
                        refresh()
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
            if folderName != nil {
                Button("Tắt sao lưu tự động", role: .destructive) {
                    AutoBackup.disable()
                    refresh()
                }
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
        } header: {
            Text("Sao lưu tự động")
        } footer: {
            Text("Mỗi ngày, lần đầu mở app sẽ ghi một bản toàn bộ vào thư mục này và giữ 8 bản gần nhất. Cần đặt mật khẩu sao lưu trước.")
        }
        .onAppear { refresh() }
    }

    private func refresh() {
        folderName = AutoBackup.folderName
        error = UserDefaults.standard.string(forKey: AutoBackup.errorKey)
    }
}
