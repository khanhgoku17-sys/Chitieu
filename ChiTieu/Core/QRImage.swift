import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Vẽ mã QR bằng CoreImage, có viền trắng để quét được.
enum QRImage {
    static func make(_ text: String, side: CGFloat = 900) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let margin: CGFloat = 60
        let scale = (side - margin * 2) / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }

        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            ctx.cgContext.interpolationQuality = .none
            UIImage(cgImage: cg).draw(in: CGRect(x: margin, y: margin,
                                                 width: side - margin * 2, height: side - margin * 2))
        }
    }
}
