import Foundation
import SwiftData

/// Sao lưu tự động: mỗi ngày lần đầu mở app ghi 1 bản vào thư mục người dùng đã chọn, giữ 8 bản.
@MainActor
enum AutoBackup {
    static let prefix = "ChiTieu-auto-"
    static let keep = 8
    static let bookmarkKey = "autoBackupBookmark"
    static let lastDayKey = "autoBackupLastDay"
    static let errorKey = "autoBackupError"

    /// Tên file cần xoá để chỉ còn `keep` bản mới nhất (tên chứa ngày giờ nên sắp theo tên là đủ).
    nonisolated static func filesToDelete(_ names: [String], keep: Int = 8) -> [String] {
        let ours = names.filter { $0.hasPrefix("ChiTieu-auto-") && $0.hasSuffix(".chitieu") }.sorted(by: >)
        return Array(ours.dropFirst(keep))
    }

    static var folderName: String? { resolveFolder()?.lastPathComponent }

    static func setFolder(_ url: URL, defaults: UserDefaults = .standard) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let bookmark = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        defaults.set(bookmark, forKey: bookmarkKey)
        defaults.removeObject(forKey: lastDayKey)
    }

    static func disable(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: bookmarkKey)
        defaults.removeObject(forKey: lastDayKey)
        defaults.removeObject(forKey: errorKey)
    }

    static func resolveFolder(defaults: UserDefaults = .standard) -> URL? {
        guard let data = defaults.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    static func runIfNeeded(context: ModelContext, now: Date = .now, defaults: UserDefaults = .standard) {
        guard let folder = resolveFolder(defaults: defaults),
              let password = KeychainStore.get(KeychainStore.backupPasswordKey) else { return }
        let today = now.formatted(.iso8601.year().month().day())
        guard defaults.string(forKey: lastDayKey) != today else { return }

        let access = folder.startAccessingSecurityScopedResource()
        defer { if access { folder.stopAccessingSecurityScopedResource() } }
        do {
            let data = try BackupService.makeBackup(context: context, range: .all, includeBills: true,
                                                    password: password, now: now)
            let name = prefix + BackupService.fileName(for: now).replacingOccurrences(of: "ChiTieu-", with: "")
            try data.write(to: folder.appending(path: name, directoryHint: .notDirectory), options: .atomic)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            for old in filesToDelete(names, keep: keep) {
                try? FileManager.default.removeItem(at: folder.appending(path: old, directoryHint: .notDirectory))
            }
            defaults.set(today, forKey: lastDayKey)
            defaults.removeObject(forKey: errorKey)
            defaults.set(now.timeIntervalSince1970, forKey: PrefKey.lastBackupDate)
        } catch {
            defaults.set(error.localizedDescription, forKey: errorKey)
        }
    }
}
