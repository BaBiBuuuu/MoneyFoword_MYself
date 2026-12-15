import XCTest
@testable import KakeiboCore

/// DD-DOM-04、DD-BAL-01〜04、DD-CAL-01〜05
final class LedgerTests: XCTestCase {
    let card = Fixtures.oliveCard.id
    let bank = Fixtures.bank.id
    let other = Fixtures.otherBank.id

    // MARK: DD-DOM-04 年月

    func test_UT047_年月の計算と文字列表現() throws {
        let m = YearMonth(date: jst("2026-12-31 23:59"), calendar: .japan)
        XCTAssertEqual(m, YearMonth(year: 2026, month: 12))
        XCTAssertEqual(m.next, YearMonth(year: 2027, month: 1))
        XCTAssertEqual(YearMonth(year: 2027, month: 1).previous, m)
        XCTAssertEqual(m.interval(in: .japan).start, jst("2026-12-01"))
        XCTAssertEqual(m.interval(in: .japan).end, jst("2027-01-01"))
        XCTAssertEqual(YearMonth(year: 2028, month: 2).dayCount(in: .japan), 29)
        XCTAssertEqual(m.description, "2026-12")
        let data = try JSONEncoder().encode([m])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #"["2026-12"]"#)
        XCTAssertEqual(try JSONDecoder().decode([YearMonth].self, from: data), [m])
        XCTAssertNil(YearMonth(string: "2026-13"))
    }

    // MARK: DD-BAL-01 状態

    func test_UT048_予定と未済は反映日時を過ぎたら確定扱い() {
        let s = tx(.cardPayment, 100, at: "2026-12-26", status: .scheduled)
        XCTAssertEqual(StatusResolver.effectiveStatus(s, now: jst("2026-12-25 23:59:59")), .scheduled)
        XCTAssertEqual(StatusResolver.effectiveStatus(s, now: jst("2026-12-26")), .confirmed)
        let f = tx(.cardPayment, 100, at: "2027-01-05", status: .failed)
        XCTAssertEqual(StatusResolver.effectiveStatus(f, now: jst("2027-01-04")), .failed)
        XCTAssertEqual(StatusResolver.effectiveStatus(f, now: jst("2027-01-05")), .confirmed)
        let p = tx(.cardSpend, 100, at: "2026-10-01", status: .provisional)
        XCTAssertEqual(StatusResolver.effectiveStatus(p, now: jst("2027-01-05")), .provisional)
    }

    func test_UT049_未確定の速報() {
        let p = tx(.cardSpend, 100, at: "2026-11-01 10:00", status: .provisional)
        XCTAssertFalse(StatusResolver.isStaleProvisional(p, now: jst("2026-12-15"), staleDays: 45, calendar: .japan))
        XCTAssertTrue(StatusResolver.isStaleProvisional(p, now: jst("2026-12-16"), staleDays: 45, calendar: .japan))
    }

    // MARK: DD-BAL-02 推定残高

    func test_UT050_推定残高は基準点以降の確定した入出金を足し引きする() {
        let anchor = BalanceAnchor(accountId: bank, at: jst("2026-12-01 09:00"), amount: 100_000)
        let txs = [
            tx(.deposit, 999, at: "2026-11-30", account: bank),                                  // 基準点より前
            tx(.deposit, 300_000, at: "2026-12-10", account: bank),
            tx(.withdrawal, 20_000, at: "2026-12-11", account: bank),
            tx(.otherDebit, 5_000, at: "2026-12-12", account: bank),
            tx(.cardPayment, 50_000, at: "2026-12-26", status: .scheduled, account: bank, transfer: card), // 未来
            tx(.transfer, 10_000, at: "2026-12-13", account: bank, transfer: other),
            tx(.transfer, 7_000, at: "2026-12-13", account: other, transfer: bank),
            tx(.deposit, 1, at: "2026-12-13", account: other),                                   // 別口座
            tx(.cardSpend, 3_000, at: "2026-12-13", account: card),                              // カード支出は影響なし
            tx(.deposit, 0, at: "2026-12-16", account: bank)                                     // 未来
        ]
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: bank, anchor: anchor, transactions: txs, now: jst("2026-12-15")),
                       100_000 + 300_000 - 20_000 - 5_000 - 10_000 + 7_000)
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: bank, anchor: anchor, transactions: txs, now: jst("2026-12-26")),
                       100_000 + 300_000 - 20_000 - 5_000 - 10_000 + 7_000 - 50_000)
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: bank, anchor: nil, transactions: txs, now: jst("2026-12-15")),
                       999 + 300_000 - 20_000 - 5_000 - 10_000 + 7_000)
    }

    func test_UT051_基準点と同時刻の取引は含めない() {
        let anchor = BalanceAnchor(accountId: bank, at: jst("2026-12-10 12:00"), amount: 1_000)
        let txs = [tx(.deposit, 500, at: "2026-12-10 12:00", account: bank),
                   tx(.deposit, 200, at: "2026-12-10 12:00:01", account: bank)]
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: bank, anchor: anchor, transactions: txs, now: jst("2026-12-15")), 1_200)
    }

    func test_UT052_未済の引落は再引落日まで残高から引かない() {
        let failed = tx(.cardPayment, 50_000, at: "2027-01-05", status: .failed, account: bank, transfer: card)
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: bank, anchor: nil, transactions: [failed], now: jst("2027-01-04")), 0)
        XCTAssertEqual(BalanceCalculator.estimatedBalance(accountId: bank, anchor: nil, transactions: [failed], now: jst("2027-01-05")), -50_000)
    }

    // MARK: DD-BAL-03 カードの未払い額

    func test_UT053_カードの未払い額() {
        let txs = [
            tx(.cardSpend, 1_000, at: "2026-12-01", status: .provisional, account: card),
            tx(.cardSpend, 2_000, at: "2026-12-02", account: card),
            tx(.cardSpend, 4_000, at: "2026-12-02", account: Fixtures.jreCard.id),
            tx(.cardPayment, 2_500, at: "2026-12-10", account: bank, transfer: card),
            tx(.cardPayment, 9_999, at: "2026-12-26", status: .scheduled, account: bank, transfer: card)
        ]
        XCTAssertEqual(BalanceCalculator.cardUnpaid(cardId: card, anchor: nil, transactions: txs, now: jst("2026-12-15")), 500)
        XCTAssertEqual(BalanceCalculator.cardUnpaid(cardId: card, anchor: nil, transactions: txs, now: jst("2026-12-26")), 500 - 9_999)
        let anchor = BalanceAnchor(accountId: card, at: jst("2026-12-01 12:00"), amount: 10_000)
        XCTAssertEqual(BalanceCalculator.cardUnpaid(cardId: card, anchor: anchor, transactions: txs, now: jst("2026-12-15")), 10_000 + 2_000 - 2_500)
    }

    // MARK: DD-BAL-04 次の引落

    func test_UT054_次の引落予定() {
        let a = tx(.cardPayment, 1, at: "2027-01-26", status: .scheduled, account: bank, transfer: card)
        let b = tx(.cardPayment, 2, at: "2026-12-26", status: .scheduled, account: bank, transfer: card)
        let done = tx(.cardPayment, 3, at: "2026-11-26", account: bank, transfer: card)
        XCTAssertEqual(BalanceCalculator.nextDebit(cardId: card, transactions: [a, b, done], now: jst("2026-12-15"))?.amount, 2)
        XCTAssertEqual(BalanceCalculator.nextDebit(cardId: card, transactions: [a, b, done], now: jst("2026-12-26"))?.amount, 1)
        XCTAssertNil(BalanceCalculator.nextDebit(cardId: Fixtures.jreCard.id, transactions: [a, b], now: jst("2026-12-15")))
    }

    // MARK: DD-CAL-01 / 02 集計

    func test_UT055_月の収支と大項目の内訳() {
        let food = Fixtures.category("food.dining")
        let conv = Fixtures.category("food.convenience")
        let train = Fixtures.category("transport.train")
        let txs = [
            tx(.cardSpend, 1_000, at: "2026-12-01", category: food),
            tx(.cardSpend, 500, at: "2026-12-31 23:59", status: .provisional, category: conv),
            tx(.withdrawal, 2_000, at: "2026-12-05", category: train),
            tx(.otherDebit, 300, at: "2026-12-26", status: .scheduled, category: train),     // 予定は計上しない
            tx(.otherDebit, 400, at: "2026-12-10", effective: "2027-01-05", status: .failed, category: train), // 未済も
            tx(.cardSpend, 9_000, at: "2026-12-02", category: food, excluded: true),          // 対象外
            tx(.cardPayment, 50_000, at: "2026-12-10", account: bank, transfer: card),         // カード代金は計上しない
            tx(.transfer, 10_000, at: "2026-12-10", account: bank, transfer: other),
            tx(.deposit, 300_000, at: "2026-12-25", category: Fixtures.category("income.salary")),
            tx(.cardSpend, 700, at: "2027-01-01", category: food),                             // 翌月
            tx(.cardSpend, 100, at: "2026-12-03")                                              // カテゴリなし → 未分類
        ]
        let s = LedgerCalculator.monthSummary(month: YearMonth(year: 2026, month: 12), transactions: txs,
                                              categories: Fixtures.categories, now: jst("2026-12-15"), calendar: .japan)
        XCTAssertEqual(s.expense, 1_000 + 500 + 2_000 + 100)
        XCTAssertEqual(s.income, 300_000)
        XCTAssertEqual(s.balance, 300_000 - 3_600)
        XCTAssertEqual(s.breakdown.map { $0.categoryId }, [Fixtures.category("transport"), Fixtures.category("food"), Fixtures.category("uncategorized")])
        XCTAssertEqual(s.breakdown.map { $0.amount }, [2_000, 1_500, 100])
        XCTAssertEqual(s.breakdown[0].ratio, 2_000.0 / 3_600.0, accuracy: 1e-9)
        XCTAssertEqual(s.expense(ofMajor: Fixtures.category("food")), 1_500)
        XCTAssertEqual(s.expense(ofMajor: Fixtures.category("housing")), 0)
    }

    func test_UT056_予定が反映日時を過ぎると集計に入る() {
        let t = tx(.otherDebit, 300, at: "2026-12-26", status: .scheduled)
        let m = YearMonth(year: 2026, month: 12)
        XCTAssertEqual(LedgerCalculator.monthSummary(month: m, transactions: [t], categories: Fixtures.categories,
                                                     now: jst("2026-12-25"), calendar: .japan).expense, 0)
        XCTAssertEqual(LedgerCalculator.monthSummary(month: m, transactions: [t], categories: Fixtures.categories,
                                                     now: jst("2026-12-26"), calendar: .japan).expense, 300)
    }

    func test_UT057_前月比() {
        let m = YearMonth(year: 2026, month: 12)
        let a = MonthSummary(month: m, expense: 120_000, income: 0, breakdown: [])
        let b = MonthSummary(month: m.previous, expense: 100_000, income: 0, breakdown: [])
        XCTAssertEqual(LedgerCalculator.compare(current: a, previous: b), 20_000)
    }

    // MARK: DD-CAL-03〜05 予算

    func summary(food: Yen, other: Yen = 0) -> MonthSummary {
        var items = [MonthSummary.Item(categoryId: Fixtures.category("food"), amount: food, ratio: 0)]
        if other > 0 { items.append(.init(categoryId: Fixtures.category("hobby"), amount: other, ratio: 0)) }
        return MonthSummary(month: YearMonth(year: 2026, month: 12), expense: food + other, income: 0, breakdown: items)
    }

    func test_UT058_特定月の予算を毎月の予算より優先する() {
        let m = YearMonth(year: 2026, month: 12)
        let monthlyAll = Budget(amount: 200_000)
        let decemberAll = Budget(month: m, amount: 250_000)
        let monthlyFood = Budget(categoryId: Fixtures.category("food"), amount: 40_000)
        let novemberFood = Budget(month: m.previous, categoryId: Fixtures.category("food"), amount: 1)
        let monthlyHobby = Budget(categoryId: Fixtures.category("hobby"), amount: 10_000)
        let r = BudgetCalculator.effectiveBudgets(month: m, budgets: [monthlyHobby, novemberFood, monthlyFood, decemberAll, monthlyAll],
                                                  categories: Fixtures.categories)
        XCTAssertEqual(r.map(\.id), [decemberAll.id, monthlyFood.id, monthlyHobby.id])
    }

    func test_UT059_予算の消化率() {
        let m = YearMonth(year: 2026, month: 12)
        let all = Budget(amount: 100_000)
        let food = Budget(categoryId: Fixtures.category("food"), amount: 40_000)
        let zero = Budget(categoryId: Fixtures.category("hobby"), amount: 0)
        let s = BudgetCalculator.statuses(month: m, budgets: [all, food, zero], summary: summary(food: 32_000, other: 8_000),
                                          categories: Fixtures.categories)
        XCTAssertEqual(s.map(\.spent), [40_000, 32_000, 8_000])
        XCTAssertEqual(s[0].rate, 0.4, accuracy: 1e-9)
        XCTAssertEqual(s[1].rate, 0.8, accuracy: 1e-9)
        XCTAssertEqual(s[1].remaining, 8_000)
        XCTAssertEqual(s[2].rate, 0)
        XCTAssertTrue(s[0].isOverall)
    }

    func test_UT060_1日あたりの使える額() {
        let m = YearMonth(year: 2026, month: 12)
        XCTAssertEqual(BudgetCalculator.dailyAllowance(amount: 40_000, spent: 10_000, month: m, now: jst("2026-12-15 20:00"), calendar: .japan),
                       30_000 / 17)
        XCTAssertEqual(BudgetCalculator.dailyAllowance(amount: 40_000, spent: 50_000, month: m, now: jst("2026-12-31"), calendar: .japan), 0)
        XCTAssertNil(BudgetCalculator.dailyAllowance(amount: 40_000, spent: 0, month: m.previous, now: jst("2026-12-15"), calendar: .japan))
    }

    func test_UT061_予算通知は新たに達した最大の閾値だけ通知しログは全部残す() {
        let m = YearMonth(year: 2026, month: 12)
        let food = Budget(categoryId: Fixtures.category("food"), amount: 40_000)
        func statuses(_ spent: Yen) -> [BudgetStatus] {
            BudgetCalculator.statuses(month: m, budgets: [food], summary: summary(food: spent), categories: Fixtures.categories)
        }
        // 79% → なし
        var r = BudgetAlertEvaluator.evaluate(statuses: statuses(31_999), logs: [], month: m)
        XCTAssertTrue(r.alerts.isEmpty)
        XCTAssertTrue(r.newLogs.isEmpty)
        // 80% ちょうど
        r = BudgetAlertEvaluator.evaluate(statuses: statuses(32_000), logs: [], month: m)
        XCTAssertEqual(r.alerts.map(\.threshold), [80])
        XCTAssertEqual(r.newLogs, [BudgetAlertLog(budgetId: food.id, month: m, threshold: 80)])
        // 一気に 100% 超え → 100 だけ通知、ログは 2 件
        r = BudgetAlertEvaluator.evaluate(statuses: statuses(45_000), logs: [], month: m)
        XCTAssertEqual(r.alerts.map(\.threshold), [100])
        XCTAssertEqual(r.newLogs.map(\.threshold), [80, 100])
        // 通知済みなら何もしない
        r = BudgetAlertEvaluator.evaluate(statuses: statuses(45_000),
                                          logs: [BudgetAlertLog(budgetId: food.id, month: m, threshold: 80),
                                                 BudgetAlertLog(budgetId: food.id, month: m, threshold: 100)], month: m)
        XCTAssertTrue(r.alerts.isEmpty)
        // 先月の通知は数えない
        r = BudgetAlertEvaluator.evaluate(statuses: statuses(32_000),
                                          logs: [BudgetAlertLog(budgetId: food.id, month: m.previous, threshold: 80)], month: m)
        XCTAssertEqual(r.alerts.map(\.threshold), [80])
    }
}
