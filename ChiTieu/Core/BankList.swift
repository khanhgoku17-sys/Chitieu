import Foundation

/// Danh sách ngân hàng phổ biến kèm mã BIN NAPAS (dùng cho VietQR ở giai đoạn 2).
/// Có thể nhập BIN tay nếu ngân hàng không có trong danh sách.
struct Bank: Identifiable, Hashable, Sendable {
    let bin: String
    let shortName: String
    var id: String { bin }
}

enum BankList {
    static let all: [Bank] = [
        Bank(bin: "970422", shortName: "MB Bank"),
        Bank(bin: "970436", shortName: "Vietcombank"),
        Bank(bin: "970407", shortName: "Techcombank"),
        Bank(bin: "970415", shortName: "VietinBank"),
        Bank(bin: "970418", shortName: "BIDV"),
        Bank(bin: "970405", shortName: "Agribank"),
        Bank(bin: "970416", shortName: "ACB"),
        Bank(bin: "970432", shortName: "VPBank"),
        Bank(bin: "970423", shortName: "TPBank"),
        Bank(bin: "970403", shortName: "Sacombank"),
        Bank(bin: "970441", shortName: "VIB"),
        Bank(bin: "970443", shortName: "SHB"),
        Bank(bin: "970437", shortName: "HDBank"),
        Bank(bin: "970426", shortName: "MSB"),
        Bank(bin: "970448", shortName: "OCB"),
        Bank(bin: "970440", shortName: "SeABank"),
        Bank(bin: "970454", shortName: "BVBank"),
        Bank(bin: "963388", shortName: "Timo (BVBank)"),
        Bank(bin: "546034", shortName: "Cake by VPBank"),
        Bank(bin: "971025", shortName: "MoMo"),
    ]

    static func name(forBIN bin: String) -> String? {
        all.first { $0.bin == bin }?.shortName
    }
}
