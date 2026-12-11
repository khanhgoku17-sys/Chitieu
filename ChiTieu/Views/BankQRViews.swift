import SwiftUI
import UIKit
import PhotosUI
import Vision
import VisionKit
import AVFoundation

/// Hai nút lấy thông tin người nhận từ QR ngân hàng: quét bằng camera hoặc chọn ảnh.
struct BankQRButtons: View {
    let onInfo: (VietQR.Info) -> Void
    @State private var showScanner = false
    @State private var scanned: VietQR.Info?
    @State private var item: PhotosPickerItem?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 20) {
                Button {
                    error = nil
                    showScanner = true
                } label: {
                    Label("Quét QR", systemImage: "qrcode.viewfinder")
                }
                .buttonStyle(.borderless)
                PhotosPicker(selection: $item, matching: .images) {
                    Label("Ảnh QR", systemImage: "photo")
                }
                .buttonStyle(.borderless)
            }
            .font(.headline)
            if let error { Text(error).font(.caption).foregroundStyle(.orange) }
        }
        // Gọi onInfo sau khi màn quét đã đóng hẳn, để màn tiếp theo hiện được.
        .fullScreenCover(isPresented: $showScanner, onDismiss: {
            if let info = scanned {
                scanned = nil
                onInfo(info)
            }
        }) {
            BankQRScanSheet { scanned = $0 }
        }
        .onChange(of: item) { _, new in
            guard let new else { return }
            Task { @MainActor in
                error = nil
                if let data = try? await new.loadTransferable(type: Data.self),
                   let info = Self.read(imageData: data) {
                    onInfo(info)
                } else {
                    error = "Không tìm thấy mã VietQR trong ảnh."
                }
                item = nil
            }
        }
    }

    static func read(imageData: Data) -> VietQR.Info? {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(data: imageData, options: [:])
        try? handler.perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue).compactMap(VietQR.parse).first
    }
}

/// Màn hình camera quét QR ngân hàng.
struct BankQRScanSheet: View {
    let onFound: (VietQR.Info) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var allowed: Bool?
    @State private var wrongCode = false

    var body: some View {
        NavigationStack {
            Group {
                if allowed == nil {
                    ProgressView()
                } else if allowed == true && DataScannerViewController.isSupported {
                    QRScanner { text in
                        guard let info = VietQR.parse(text) else {
                            wrongCode = true
                            return false
                        }
                        onFound(info)
                        dismiss()
                        return true
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .overlay(alignment: .bottom) {
                        Text(wrongCode ? "Mã này không phải VietQR ngân hàng" : "Đưa mã QR ngân hàng vào khung hình")
                            .padding(10)
                            .background(.thinMaterial, in: Capsule())
                            .padding(.bottom, 30)
                    }
                } else {
                    ContentUnavailableView("Không dùng được camera", systemImage: "camera",
                                           description: Text("Cho phép camera trong Cài đặt iPhone › Chi Tiêu, hoặc dùng \"Ảnh QR\"."))
                }
            }
            .navigationTitle("Quét QR ngân hàng")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
            .task { allowed = await AVCaptureDevice.requestAccess(for: .video) }
        }
    }
}

struct QRScanner: UIViewControllerRepresentable {
    /// Trả true nếu đã nhận mã (ngừng nghe tiếp).
    let onCode: (String) -> Bool

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning { try? scanner.startScanning() }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Bool
        private var done = false
        init(onCode: @escaping (String) -> Bool) { self.onCode = onCode }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for item in addedItems where !done {
                if case .barcode(let code) = item, let text = code.payloadStringValue {
                    done = onCode(text)
                }
            }
        }
    }
}
