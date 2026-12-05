import Foundation

/// Ảnh bill lưu trong Documents/Bills (không lưu ra Thư viện Ảnh).
enum BillStore {
    static var directory: URL {
        let dir = URL.documentsDirectory.appending(path: "Bills", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func url(for fileName: String) -> URL {
        directory.appending(path: fileName, directoryHint: .notDirectory)
    }

    static func save(jpeg data: Data) throws -> String {
        let name = UUID().uuidString + ".jpg"
        try data.write(to: url(for: name), options: .atomic)
        return name
    }

    @MainActor
    static func deleteFiles(for txn: Txn) {
        for a in txn.attachments {
            try? FileManager.default.removeItem(at: url(for: a.fileName))
        }
    }
}
