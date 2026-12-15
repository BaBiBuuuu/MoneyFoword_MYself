import Foundation

/// DD-FMT-01 金額の表示。ロケールに依存しない
public enum YenFormatter {
    /// 1280 → "1,280円"
    public static func format(_ amount: Yen) -> String {
        grouped(amount) + "円"
    }

    /// 1280 → "1,280"
    public static func grouped(_ amount: Yen) -> String {
        let negative = amount < 0
        let digits = Array(String(amount.magnitude))
        var out: [Character] = []
        for (i, ch) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(ch)
        }
        return (negative ? "-" : "") + String(out)
    }
}
