import Foundation
import Photos

/// Album "QR Tạm" trong Thư viện Ảnh để Momo đọc mã QR.
enum QRAlbum {
    static let name = "QR Tạm"
    private static let lastCleanupKey = "lastQRCleanupDay"

    enum AlbumError: Error, LocalizedError {
        case noAccess
        var errorDescription: String? {
            "App cần quyền truy cập TẤT CẢ ảnh để tạo album \"QR Tạm\". Vào Cài đặt iPhone › Chi Tiêu › Ảnh › Toàn quyền truy cập."
        }
    }

    static func save(pngData: Data) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized else { throw AlbumError.noAccess }
        try await PHPhotoLibrary.shared().performChanges {
            let creation = PHAssetCreationRequest.forAsset()
            creation.addResource(with: .photo, data: pngData, options: nil)
            guard let placeholder = creation.placeholderForCreatedAsset else { return }
            let albumRequest: PHAssetCollectionChangeRequest?
            if let album = findAlbum() {
                albumRequest = PHAssetCollectionChangeRequest(for: album)
            } else {
                albumRequest = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: name)
            }
            albumRequest?.addAssets([placeholder] as NSArray)
        }
    }

    /// Chủ nhật, lần đầu mở app trong ngày: xoá cả album (iOS sẽ hỏi xác nhận).
    static func cleanupIfSunday(now: Date = .now) async {
        guard Calendar.current.component(.weekday, from: now) == 1 else { return }
        let today = now.formatted(.iso8601.year().month().day())
        guard UserDefaults.standard.string(forKey: lastCleanupKey) != today else { return }
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized,
              findAlbum() != nil else { return }
        UserDefaults.standard.set(today, forKey: lastCleanupKey)
        try? await PHPhotoLibrary.shared().performChanges {
            guard let album = findAlbum() else { return }
            let assets = PHAsset.fetchAssets(in: album, options: nil)
            PHAssetChangeRequest.deleteAssets(assets)
            PHAssetCollectionChangeRequest.deleteAssetCollections([album] as NSArray)
        }
    }

    private static func findAlbum() -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title = %@", name)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject
    }
}
