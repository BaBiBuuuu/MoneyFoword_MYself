import Foundation

/// 正規表現を Sendable に包む（NSRegularExpression はスレッド安全）
public final class CompiledRegex: @unchecked Sendable {
    public let pattern: String
    let regex: NSRegularExpression

    public init(_ pattern: String, dotAll: Bool = false, caseInsensitive: Bool = false) throws {
        var options: NSRegularExpression.Options = [.anchorsMatchLines]
        if dotAll { options.insert(.dotMatchesLineSeparators) }
        if caseInsensitive { options.insert(.caseInsensitive) }
        self.pattern = pattern
        self.regex = try NSRegularExpression(pattern: pattern, options: options)
    }

    /// 最初の一致のキャプチャ（0 = 全体）。一致しなければ nil
    public func firstMatch(in text: String) -> [String?]? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }

    /// 最初の一致の終わりの位置（UTF-16）。一致しなければ nil
    func firstMatchEnd(in text: String) -> Int? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        return m.range.location + m.range.length
    }

    public func matches(_ text: String) -> Bool {
        let ns = text as NSString
        return regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: ns.length)) != nil
    }

    public func replacingMatches(in text: String, with template: String) -> String {
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }
}

/// DD-PAR-01 本文・件名などの正規化（FR-IMP-21）
public enum TextNormalizer {
    private static let htmlHint = try! CompiledRegex("<(html|body|br|div|td|p)[\\s>/]", caseInsensitive: true)
    private static let scriptStyle = try! CompiledRegex("<(script|style)[^>]*>.*?</\\1\\s*>", dotAll: true, caseInsensitive: true)
    private static let blockBreak = try! CompiledRegex("<br\\s*/?>|</(p|div|tr|td|th|li|h[1-6])\\s*>", caseInsensitive: true)
    private static let anyTag = try! CompiledRegex("<[^>]+>", dotAll: true)
    private static let numericEntity = try! CompiledRegex("&#(x[0-9a-fA-F]+|[0-9]+);")
    private static let spaces = try! CompiledRegex("[ \\t\\u00A0\\u3000]+")
    private static let blankLines = try! CompiledRegex("\\n{3,}")

    /// 表示・解析用の正規化
    public static func normalize(_ input: String) -> String {
        var s = input
        // 1. HTML
        if htmlHint.matches(s) {
            s = scriptStyle.replacingMatches(in: s, with: "")
            s = blockBreak.replacingMatches(in: s, with: "\n")
            s = anyTag.replacingMatches(in: s, with: "")
            s = decodeEntities(s)
        }
        // 2. 改行
        s = s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        // 3. NFKC
        s = s.precomposedStringWithCompatibilityMapping
        // 4. ゼロ幅文字
        for z in ["\u{200B}", "\u{200C}", "\u{200D}", "\u{FEFF}"] {
            s = s.replacingOccurrences(of: z, with: "")
        }
        // 5. 行ごとの空白
        let lines = s.components(separatedBy: "\n").map { line -> String in
            spaces.replacingMatches(in: line, with: " ").trimmingCharacters(in: .whitespaces)
        }
        s = lines.joined(separator: "\n")
        // 6. 連続する空行
        s = blankLines.replacingMatches(in: s, with: "\n\n")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 比較用のキー（空白を除き英字を大文字に。DC-04）
    public static func key(_ input: String) -> String {
        let n = normalize(input)
        return n.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }
            .map(String.init).joined().uppercased()
    }

    static func decodeEntities(_ input: String) -> String {
        var s = input
        let named: [(String, String)] = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'")]
        for (k, v) in named { s = s.replacingOccurrences(of: k, with: v) }
        // 数値参照
        while let groups = numericEntity.firstMatch(in: s), let whole = groups[0], let code = groups[1] {
            let value: UInt32?
            if code.hasPrefix("x") || code.hasPrefix("X") {
                value = UInt32(code.dropFirst(), radix: 16)
            } else {
                value = UInt32(code)
            }
            let replacement = value.flatMap { Unicode.Scalar($0) }.map { String(Character($0)) } ?? ""
            s = s.replacingOccurrences(of: whole, with: replacement)
        }
        // &amp; は最後（二重の展開を防ぐ）
        return s.replacingOccurrences(of: "&amp;", with: "&")
    }
}

/// DD-PAR-02 差出人アドレスの取り出し
public enum SenderAddress {
    private static let angle = try! CompiledRegex("<([^>]+)>")
    private static let address = try! CompiledRegex("[^\\s<>\"]+@[^\\s<>\"]+")

    public static func extract(_ sender: String) -> String {
        let inner = angle.firstMatch(in: sender)?[1] ?? sender
        if let found = address.firstMatch(in: inner)?[0] {
            return found.lowercased()
        }
        return sender.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
