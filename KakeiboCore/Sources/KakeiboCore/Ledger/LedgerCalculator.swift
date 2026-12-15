import Foundation

/// 月の集計結果
public struct MonthSummary: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var categoryId: UUID?
        public var amount: Yen
        public var ratio: Double
    }

    public var month: YearMonth
    public var expense: Yen
    public var income: Yen
    public var balance: Yen { income - expense }
    /// 大項目ごとの支出（金額の大きい順）
    public var breakdown: [Item]

    public func expense(ofMajor categoryId: UUID) -> Yen {
        breakdown.first { $0.categoryId == categoryId }?.amount ?? 0
    }
}

/// DD-CAL-01, 02 月の集計（BR-10）
public enum LedgerCalculator {
    /// 集計対象か（BR-10 の ② ③）
    public static func isCounted(_ t: Transaction, now: Date) -> Bool {
        guard !t.excluded else { return false }
        let s = StatusResolver.effectiveStatus(t, now: now)
        return s == .provisional || s == .confirmed
    }

    public static func monthSummary(month: YearMonth, transactions: [Transaction], categories: [Category],
                                    now: Date, calendar: Calendar) -> MonthSummary {
        let range = month.interval(in: calendar)
        var expense = 0
        var income = 0
        var byMajor: [UUID?: Yen] = [:]
        let uncategorized = categories.category(key: DefaultCategories.uncategorizedKey)?.id
        for t in transactions where t.occurredAt >= range.start && t.occurredAt < range.end && isCounted(t, now: now) {
            if t.type.isExpense {
                expense += t.amount
                let major = categories.major(of: t.categoryId)?.id ?? uncategorized
                byMajor[major, default: 0] += t.amount
            } else if t.type.isIncome {
                income += t.amount
            }
        }
        let items = byMajor.map { key, value in
            MonthSummary.Item(categoryId: key, amount: value,
                              ratio: expense == 0 ? 0 : Double(value) / Double(expense))
        }.sorted { ($0.amount, $1.categoryId?.uuidString ?? "") > ($1.amount, $0.categoryId?.uuidString ?? "") }
        return MonthSummary(month: month, expense: expense, income: income, breakdown: items)
    }

    /// 前月比（FR-SUM-02）
    public static func compare(current: MonthSummary, previous: MonthSummary) -> Yen {
        current.expense - previous.expense
    }
}
