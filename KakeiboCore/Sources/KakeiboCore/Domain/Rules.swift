import Foundation

/// DD-DOM-11 店名のルールの一致のしかた（FR-CAT-05）
public enum MerchantMatchKind: String, Codable, Sendable, CaseIterable {
    case exact
    case prefix
    case contains

    public var displayName: String {
        switch self {
        case .exact: return "同じ名前"
        case .prefix: return "この文字で始まる"
        case .contains: return "この文字を含む"
        }
    }
}

/// DD-DOM-11 店名のルール（FR-CAT-05）
public struct MerchantRule: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var pattern: String
    public var match: MerchantMatchKind
    public var categoryId: UUID
    public var updatedAt: Date

    public init(id: UUID = UUID(), pattern: String, match: MerchantMatchKind = .exact, categoryId: UUID, updatedAt: Date) {
        self.id = id
        self.pattern = pattern
        self.match = match
        self.categoryId = categoryId
        self.updatedAt = updatedAt
    }
}

/// DD-CLS-01 店名のルールでカテゴリを決める（FR-CAT-05）
public enum MerchantClassifier {
    /// 店名に合うルール。同じ名前 → 始まる → 含む の順、同じなら文字の長いもの、新しいものを使う。
    /// 全角・半角、大文字・小文字、空白の違いは区別しない
    public static func match(merchant: String, rules: [MerchantRule]) -> MerchantRule? {
        let name = TextNormalizer.key(merchant)
        guard !name.isEmpty else { return nil }
        func rank(_ r: MerchantRule) -> (Int, Int, Date)? {
            let p = TextNormalizer.key(r.pattern)
            guard !p.isEmpty else { return nil }
            switch r.match {
            case .exact: return name == p ? (2, p.count, r.updatedAt) : nil
            case .prefix: return name.hasPrefix(p) ? (1, p.count, r.updatedAt) : nil
            case .contains: return name.contains(p) ? (0, p.count, r.updatedAt) : nil
            }
        }
        var best: (rule: MerchantRule, rank: (Int, Int, Date))?
        for r in rules {
            guard let k = rank(r) else { continue }
            if let b = best, !(b.rank < k) { continue }
            best = (r, k)
        }
        return best?.rule
    }

    /// 取引の種別に合うカテゴリ。ルールがなければ nil。カード代金と振替には使わない
    public static func categoryId(merchant: String, type: TransactionType, rules: [MerchantRule],
                                  categories: [Category]) -> UUID? {
        guard type.isExpense || type.isIncome else { return nil }
        let kind: CategoryKind = type.isIncome ? .income : .expense
        let usable = rules.filter { categories.category(id: $0.categoryId)?.kind == kind }
        return match(merchant: merchant, rules: usable)?.categoryId
    }
}

/// DD-CLS-02 カテゴリの変更から店名のルールを作る（FR-CAT-06）
public enum MerchantRuleLearner {
    /// 保存するルール。学習しないとき（手入力の取引、店名なし、店名の代わりの決まり文句、未分類への変更、
    /// 今のルールで同じカテゴリになる店）は nil
    public static func learn(before: Transaction, type: TransactionType, categoryId: UUID?, rules: [MerchantRule],
                             categories: [Category], genericMerchants: Set<String>, now: Date,
                             makeId: () -> UUID) -> MerchantRule? {
        guard before.rawMailId != nil, before.categoryId != categoryId, let categoryId,
              categoryId != DefaultCategories.id(forKey: DefaultCategories.uncategorizedKey),
              type.isExpense || type.isIncome,
              categories.category(id: categoryId)?.kind == (type.isIncome ? .income : .expense) else { return nil }
        let k = TextNormalizer.key(before.merchant)
        guard !k.isEmpty, !genericMerchants.contains(where: { TextNormalizer.key($0) == k }) else { return nil }
        guard MerchantClassifier.categoryId(merchant: before.merchant, type: type, rules: rules,
                                            categories: categories) != categoryId else { return nil }
        if var same = rules.first(where: { $0.match == .exact && TextNormalizer.key($0.pattern) == k }) {
            same.categoryId = categoryId
            same.updatedAt = now
            return same
        }
        return MerchantRule(id: makeId(), pattern: TextNormalizer.normalize(before.merchant), match: .exact,
                            categoryId: categoryId, updatedAt: now)
    }
}

/// DD-DOM-12 毎月決まった支払い（FR-FIX-01）
public struct FixedCost: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var amount: Yen
    /// 支払う日（1〜31）。その日がない月は月末
    public var day: Int
    /// 支払う口座・カード。nil は現金など
    public var accountId: UUID?
    public var categoryId: UUID?
    public var memo: String
    /// 記録を始める月
    public var startMonth: YearMonth
    /// 記録が済んだ最後の月。記録した取引を消しても、同じ月をもう一度は記録しない
    public var recordedThrough: YearMonth?

    public init(id: UUID = UUID(), name: String, amount: Yen, day: Int, accountId: UUID? = nil, categoryId: UUID? = nil,
                memo: String = "", startMonth: YearMonth, recordedThrough: YearMonth? = nil) {
        self.id = id
        self.name = name
        self.amount = amount
        self.day = day
        self.accountId = accountId
        self.categoryId = categoryId
        self.memo = memo
        self.startMonth = startMonth
        self.recordedThrough = recordedThrough
    }

    /// その月の支払日（0:00）
    public func dueDate(in month: YearMonth, calendar: Calendar) -> Date {
        let d = min(max(day, 1), month.dayCount(in: calendar))
        return calendar.date(from: DateComponents(year: month.year, month: month.month, day: d)) ?? month.start(in: calendar)
    }

    /// 次に記録する月
    public var nextMonth: YearMonth {
        guard let done = recordedThrough else { return startMonth }
        return max(done.next, startMonth)
    }
}

/// DD-FIX-01 毎月決まった支払いから取引を作る（FR-FIX-01）
public enum FixedCostScheduler {
    /// 支払日が来ていて、まだ記録していない月の取引と、進めた後の設定。しばらく開かなかった月の分もまとめて作る
    public static func due(_ cost: FixedCost, accounts: [Account], now: Date, calendar: Calendar)
        -> (transactions: [Transaction], updated: FixedCost) {
        var updated = cost
        var out: [Transaction] = []
        let current = YearMonth(date: now, calendar: calendar)
        var month = cost.nextMonth
        while month <= current {
            let date = cost.dueDate(in: month, calendar: calendar)
            guard date <= now else { break }
            out.append(Transaction(
                // 同じ月の分は必ず同じ ID になるので、二重に動いても 1 件のまま
                id: UUID.deterministic(from: "kakeibo.fixed.\(cost.id.uuidString).\(month)"),
                occurredAt: date, amount: cost.amount, type: type(for: cost, accounts: accounts), status: .confirmed,
                accountId: cost.accountId, merchant: cost.name, categoryId: cost.categoryId, memo: cost.memo,
                createdAt: now, updatedAt: now))
            updated.recordedThrough = month
            month = month.next
        }
        return (out, updated)
    }

    /// カード → カード支出、銀行 → 口座引落（その他）、口座なし → 出金
    public static func type(for cost: FixedCost, accounts: [Account]) -> TransactionType {
        guard let a = accounts.first(where: { $0.id == cost.accountId }) else { return .withdrawal }
        return a.kind == .card ? .cardSpend : .otherDebit
    }
}
