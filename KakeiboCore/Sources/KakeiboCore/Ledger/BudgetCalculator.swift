import Foundation

/// 予算 1 件の状況
public struct BudgetStatus: Equatable, Sendable {
    public var budget: Budget
    public var spent: Yen
    /// 消化率（0.8 = 80%）
    public var rate: Double
    public var remaining: Yen { budget.amount - spent }
    public var isOverall: Bool { budget.categoryId == nil }
}

/// DD-CAL-03〜05 予算（FR-BUD-01〜05）
public enum BudgetCalculator {
    public static let thresholds = [80, 100]

    /// その月に使う予算（特定月を優先）。全体が先、あとは大項目の並び順
    public static func effectiveBudgets(month: YearMonth, budgets: [Budget], categories: [Category]) -> [Budget] {
        var byTarget: [UUID?: Budget] = [:]
        for b in budgets where b.month == nil { byTarget[b.categoryId] = b }
        for b in budgets where b.month == month { byTarget[b.categoryId] = b }
        return byTarget.values.sorted { a, b in
            let oa = a.categoryId.flatMap { categories.category(id: $0)?.sortOrder } ?? -1
            let ob = b.categoryId.flatMap { categories.category(id: $0)?.sortOrder } ?? -1
            return oa < ob
        }
    }

    public static func statuses(month: YearMonth, budgets: [Budget], summary: MonthSummary,
                                categories: [Category]) -> [BudgetStatus] {
        effectiveBudgets(month: month, budgets: budgets, categories: categories).map { b in
            let spent = b.categoryId.map { summary.expense(ofMajor: $0) } ?? summary.expense
            let rate = b.amount > 0 ? Double(spent) / Double(b.amount) : 0
            return BudgetStatus(budget: b, spent: spent, rate: rate)
        }
    }

    /// 1 日あたりの使える額（FR-BUD-04）。今月でなければ nil
    public static func dailyAllowance(amount: Yen, spent: Yen, month: YearMonth, now: Date, calendar: Calendar) -> Yen? {
        guard YearMonth(date: now, calendar: calendar) == month else { return nil }
        let day = calendar.component(.day, from: now)
        let remainingDays = month.dayCount(in: calendar) - day + 1
        guard remainingDays > 0 else { return nil }
        return max(0, amount - spent) / remainingDays
    }
}

/// DD-CAL-05 予算通知の判定
public enum BudgetAlertEvaluator {
    public struct Alert: Equatable, Sendable {
        public var status: BudgetStatus
        public var threshold: Int
    }

    /// 通知するもの（予算ごとに最も大きい閾値 1 件）と、新たに残すログ
    public static func evaluate(statuses: [BudgetStatus], logs: [BudgetAlertLog],
                                month: YearMonth) -> (alerts: [Alert], newLogs: [BudgetAlertLog]) {
        var alerts: [Alert] = []
        var newLogs: [BudgetAlertLog] = []
        for s in statuses where s.budget.amount > 0 {
            let reached = BudgetCalculator.thresholds.filter { th in
                s.rate * 100 >= Double(th)
                    && !logs.contains { $0.budgetId == s.budget.id && $0.month == month && $0.threshold == th }
            }
            guard let top = reached.max() else { continue }
            alerts.append(Alert(status: s, threshold: top))
            newLogs += reached.map { BudgetAlertLog(budgetId: s.budget.id, month: month, threshold: $0) }
        }
        return (alerts, newLogs)
    }
}
