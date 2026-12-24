import Foundation

/// DD-NTC-01 通知の文言
public enum NoticeFormatter {
    public static func recorded(_ t: Transaction, accountName: String, categories: [Category],
                                showAmount: Bool, reconciled: Bool = false) -> RecordedNotice {
        let body: String
        if t.amountNeedsInput {
            let what = t.merchant.isEmpty ? t.type.displayName : t.merchant
            body = "\(what)がありました。長押しして金額を入力してください"
        } else {
            let amount = showAmount ? YenFormatter.format(t.amount) + " " : ""
            let merchant = t.merchantNeedsInput ? "（店名を入力）" : t.merchant
            if reconciled {
                body = "確定 " + amount + merchant
            } else {
                body = amount + merchant + " → " + categories.pathName(of: t.categoryId)
            }
        }
        return RecordedNotice(transactionId: t.id, title: accountName,
                              body: body.trimmingCharacters(in: .whitespaces), needsInput: t.needsInput)
    }

    public static func unparsed(_ mail: RawMail) -> UnparsedNotice {
        UnparsedNotice(rawMailId: mail.id, title: "未解析のメールがあります",
                       body: mail.subject.isEmpty ? (mail.failureReason ?? "（件名なし）") : mail.subject)
    }

    public static func budget(_ alert: BudgetAlertEvaluator.Alert, month: YearMonth, categories: [Category]) -> BudgetNotice {
        let s = alert.status
        let name = s.budget.categoryId.flatMap { categories.category(id: $0)?.name } ?? "全体"
        let title = alert.threshold >= 100 ? "予算を超えました" : "予算の\(alert.threshold)%に達しました"
        let body = "\(name): \(YenFormatter.format(s.spent)) / \(YenFormatter.format(s.budget.amount))"
        return BudgetNotice(budgetId: s.budget.id, month: month, threshold: alert.threshold, title: title, body: body)
    }

    /// ショートカットに返す・一覧に出す 1 行の要約
    public static func summary(_ t: Transaction, accountName: String) -> String {
        var parts = [accountName]
        if !t.amountNeedsInput { parts.append(YenFormatter.format(t.amount)) }
        parts.append(t.merchant.isEmpty ? t.type.displayName : t.merchant)
        return parts.joined(separator: " ")
    }
}

/// DD-UPD-02 通知のテキスト入力の分解（IF-03）
public struct NoteInput: Equatable, Sendable {
    public var amount: Yen?
    public var merchant: String?
    public var tags: [String]
    public var memo: String?

    public init(amount: Yen? = nil, merchant: String? = nil, tags: [String] = [], memo: String? = nil) {
        self.amount = amount
        self.merchant = merchant
        self.tags = tags
        self.memo = memo
    }
}

public enum NoteInputParser {
    private static let amountWord = try! CompiledRegex("^-?[0-9,]+円?$")

    public static func parse(_ text: String, needsAmount: Bool, needsMerchant: Bool) -> NoteInput {
        let normalized = TextNormalizer.normalize(text)
        var lines: [[String]] = normalized.components(separatedBy: "\n").map { line in
            line.split(separator: " ").map(String.init)
        }
        let nonEmptyLineCount = lines.filter { !$0.isEmpty }.count
        // タグ
        var tags: [String] = []
        for i in lines.indices {
            lines[i] = lines[i].filter { word in
                guard word.hasPrefix("#") else { return true }
                let name = String(word.dropFirst())
                if !name.isEmpty && !tags.contains(name) { tags.append(name) }
                // "#" で始まる語はメモ・店名に残さない
                return false
            }
        }
        // 金額
        var amount: Yen?
        if needsAmount {
            outer: for i in lines.indices {
                for (j, word) in lines[i].enumerated() where amountWord.matches(word) {
                    if let v = AmountParser.parse(word) {
                        amount = v
                        lines[i].remove(at: j)
                        break outer
                    }
                }
            }
        }
        // 店名
        var merchant: String?
        if needsMerchant, let first = lines.firstIndex(where: { !$0.isEmpty }) {
            if nonEmptyLineCount >= 2 {
                merchant = lines[first].joined(separator: " ")
                lines[first] = []
            } else {
                merchant = lines[first].removeFirst()
            }
        }
        // メモ
        let memo = lines.map { $0.joined(separator: " ") }.filter { !$0.isEmpty }.joined(separator: "\n")
        return NoteInput(amount: amount, merchant: merchant, tags: tags, memo: memo.isEmpty ? nil : memo)
    }
}
