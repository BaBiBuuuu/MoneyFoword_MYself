import Foundation

/// DD-PAR-08 転送されたメールから元のメールを取り出す（FR-IMP-25）
///
/// Gmail の「---------- 転送メッセージ ---------」や、iPhone のメール App の「転送されたメッセージ:」の
/// すぐ下にある差出人・件名を元のメールのものとし、その下を本文とする。転送が重なっていれば、いちばん内側まで取り出す。
/// 受信日時は転送メールのもの（ショートカットが渡した値）のまま。利用日時は本文から取る。
public enum ForwardedMail {
    /// 転送の区切りの行（正規化した後の 1 行）
    private static let marker = try! CompiledRegex(
        "^(?:-{2,} ?(?:転送メッセージ|転送されたメッセージ|元のメッセージ|Forwarded message|Original Message) ?-*"
        + "|(?:Begin forwarded message|転送されたメッセージ|転送メッセージ|開始転送メッセージ) ?:?)$",
        caseInsensitive: true)
    private static let keys = "From|Sent|Date|Subject|To|Cc|差出人|送信者|送信日時|日付|件名|宛先|宛て先"
    /// 1 行に見出しがいくつも並んでいるとき（HTML の転送など）に、見出しの前で行を分ける
    private static let keyStart = try! CompiledRegex(" (?=(?:\(keys)) ?:)", caseInsensitive: true)
    private static let headerLine = try! CompiledRegex("^(\(keys)) ?: ?(.*)$", caseInsensitive: true)
    /// 件名の「Fwd:」「転送:」など
    private static let subjectPrefix = try! CompiledRegex("^(?:(?:Fwd?|FW|転送) ?: ?)+", caseInsensitive: true)

    /// 転送されたメールなら元のメールを返す。転送でなければ nil
    public static func unwrap(_ mail: MailInput) -> MailInput? {
        var current = mail
        var found = false
        for _ in 0..<3 {
            guard let inner = unwrapOnce(current) else { break }
            current = inner
            found = true
        }
        return found ? current : nil
    }

    static func unwrapOnce(_ mail: MailInput) -> MailInput? {
        let lines = TextNormalizer.normalize(mail.body).components(separatedBy: "\n")
        guard let m = lines.firstIndex(where: { marker.matches($0) }) else { return nil }
        var i = m + 1
        while i < lines.count, lines[i].isEmpty { i += 1 }

        var sender: String?
        var subject: String?
        while i < lines.count, !lines[i].isEmpty {
            let parts = keyStart.replacingMatches(in: lines[i], with: "\n").components(separatedBy: "\n")
            guard let first = parts.first, headerLine.matches(first) else { break }
            for p in parts {
                guard let g = headerLine.firstMatch(in: p), let key = g[1]?.lowercased(), let value = g[2] else { continue }
                switch key {
                case "from", "差出人", "送信者": if sender == nil { sender = value }
                case "subject", "件名": if subject == nil { subject = value }
                default: break
                }
            }
            i += 1
        }
        // 元の差出人のアドレスが取れなければ、転送として扱わない
        guard let sender, SenderAddress.extract(sender).contains("@") else { return nil }
        let body = lines[i...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let innerSubject = subject ?? subjectPrefix.replacingMatches(in: TextNormalizer.normalize(mail.subject), with: "")
        return MailInput(body: body, subject: innerSubject, sender: sender, receivedAt: mail.receivedAt)
    }
}
