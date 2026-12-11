import SwiftUI

/// Số tiền có màu theo chiều (+ xanh, − đỏ).
struct AmountText: View {
    let amount: Int
    var signed = true
    var font: Font = .body

    var body: some View {
        Text(Money.format(amount, signed: signed))
            .font(font.monospacedDigit())
            .foregroundStyle(amount > 0 ? Color.green : (amount < 0 ? Color.red : Color.primary))
    }
}

/// Bàn phím số tự vẽ để nhập tiền nhanh (có phím 000).
struct NumberPad: View {
    @Binding var value: Int
    private let maxValue = 999_999_999_999

    private let rows: [[String]] = [
        ["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["000", "0", "⌫"],
    ]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { key in
                        Button { tap(key) } label: {
                            Text(key)
                                .font(.title2.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func tap(_ key: String) {
        switch key {
        case "⌫": value /= 10
        case "000": if value > 0, value <= maxValue / 1000 { value *= 1000 }
        default:
            if let d = Int(key), value <= (maxValue - d) / 10 { value = value * 10 + d }
        }
    }
}

/// Nút dạng "chip" chọn nhanh.
struct Chip: View {
    let title: String
    var icon: String? = nil
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon) }
                Text(title).lineLimit(1)
            }
            .font(.subheadline)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(selected ? Color.accentColor : Color(.secondarySystemBackground), in: Capsule())
            .foregroundStyle(selected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }
}

/// Ô nhập số tiền dạng text (bàn phím số hệ thống), hiển thị có dấu chấm.
struct MoneyField: View {
    let title: String
    @Binding var value: Int
    var allowNegative = false
    @State private var text = ""

    var body: some View {
        TextField(title, text: $text)
            .keyboardType(allowNegative ? .numbersAndPunctuation : .numberPad)
            .multilineTextAlignment(.trailing)
            .onAppear { text = value == 0 ? "" : Money.grouped(value) }
            .onChange(of: value) { _, v in
                if (Money.parseDigits(text) ?? 0) != abs(v) { text = v == 0 ? "" : Money.grouped(v) }
            }
            .onChange(of: text) { _, new in
                let negative = allowNegative && new.trimmingCharacters(in: .whitespaces).hasPrefix("-")
                let n = Money.parseDigits(new) ?? 0
                let v = negative ? -n : n
                if v != value { value = v }
                let formatted = n == 0 ? (negative ? "-" : "") : (negative ? "-" : "") + Money.grouped(n)
                if formatted != new { text = formatted }
            }
    }
}

extension Date {
    var shortVN: String { formatted(.dateTime.day(.twoDigits).month(.twoDigits).year()) }
    var timeVN: String { formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
}
