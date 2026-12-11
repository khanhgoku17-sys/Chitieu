import SwiftUI
import SwiftData

/// Kho dữ liệu dùng chung cho app và App Intents.
enum AppContainer {
    static let shared: ModelContainer = {
        let schema = Schema(AppSchema.models)
        let config = ModelConfiguration("ChiTieu", schema: schema)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            // Không tự xoá dữ liệu khi lỗi: dừng hẳn để không mất gì.
            fatalError("Không mở được dữ liệu ChiTieu: \(error)")
        }
    }()
}

@main
struct ChiTieuApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(AppContainer.shared)
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @State private var pending: PendingPayment?

    var body: some View {
        TabView(selection: $tab) {
            OverviewView()
                .tabItem { Label("Tổng quan", systemImage: "house") }.tag(0)
            TransactionsView()
                .tabItem { Label("Giao dịch", systemImage: "list.bullet.rectangle") }.tag(1)
            DebtsView()
                .tabItem { Label("Công nợ", systemImage: "arrow.left.arrow.right") }.tag(2)
            ContactsView()
                .tabItem { Label("Danh bạ", systemImage: "person.2") }.tag(3)
            SettingsView()
                .tabItem { Label("Cài đặt", systemImage: "gearshape") }.tag(4)
        }
        .onAppear {
            Seeder.seedIfNeeded(context)
            becameActive()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { becameActive() }
        }
        .alert("Đã chuyển xong?",
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
               presenting: pending) { payment in
            Button("Đã chuyển") {
                Ledger.record(payment, context: context)
                PendingPayment.clear()
            }
            Button("Chưa", role: .cancel) { PendingPayment.clear() }
        } message: { payment in
            Text("\(Money.format(payment.amount)) cho \(payment.recipientName)")
        }
    }

    /// Mỗi lần app quay lại: hỏi khoản đang chờ, sao lưu tự động, dọn album QR ngày Chủ nhật.
    private func becameActive() {
        pending = PendingPayment.load()
        AutoBackup.runIfNeeded(context: context)
        Task { await QRAlbum.cleanupIfSunday() }
    }
}

/// Khoá UserDefaults dùng chung.
enum PrefKey {
    static let lastAccountID = "lastAccountID"
    static let lastBackupDate = "lastBackupDate"
}
