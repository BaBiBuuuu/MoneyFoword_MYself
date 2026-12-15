import Foundation

/// DD-PAR-05 金額の変換
public enum AmountParser {
    public static func parse(_ raw: String) -> Yen? {
        var s = TextNormalizer.normalize(raw)
        s = s.replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "円", with: "")
        var negative = false
        if s.hasPrefix("-") || s.hasPrefix("▲") {
            negative = true
            s.removeFirst()
        }
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }), let v = Int(s) else { return nil }
        return negative ? -v : v
    }
}

/// DD-PAR-05 日時の変換（Asia/Tokyo 固定。DC-03）
public enum DateParser {
    public static func parse(_ raw: String, formats: [String], receivedAt: Date) -> Date? {
        let value = raw.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).joined(separator: " ")
        for format in formats {
            if format.contains("y") {
                if let d = date(value, format: format) { return d.flooredToSecond }
            } else if let d = inferYear(value, format: format, receivedAt: receivedAt) {
                return d.flooredToSecond
            }
        }
        return nil
    }

    static func date(_ value: String, format: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = Calendar.japan.timeZone
        f.isLenient = false
        f.dateFormat = format
        return f.date(from: value)
    }

    /// 年のない書式: 受信年・前年・翌年のうち受信日時に最も近いもの
    static func inferYear(_ value: String, format: String, receivedAt: Date) -> Date? {
        let year = Calendar.japan.component(.year, from: receivedAt)
        let candidates = [year - 1, year, year + 1].compactMap { y in
            date("\(y) " + value, format: "yyyy " + format)
        }
        return candidates.min { abs($0.timeIntervalSince(receivedAt)) < abs($1.timeIntervalSince(receivedAt)) }
    }
}

/// DD-PAR-04 項目の抽出
public enum FieldExtractor {
    public static func extract(_ rule: MailTemplate.FieldRule, regex: CompiledRegex,
                               body: String, subject: String) -> String? {
        let text = rule.source == .subject ? subject : body
        guard let groups = regex.firstMatch(in: text) else { return nil }
        let index = rule.group ?? 1
        guard index < groups.count, var value = groups[index] else { return nil }
        if rule.joinLines ?? false {
            value = value.replacingOccurrences(of: "\n", with: "")
        }
        value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
