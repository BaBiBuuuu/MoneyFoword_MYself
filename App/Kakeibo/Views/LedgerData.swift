import Foundation
import Observation
import KakeiboCore

/// ObjectiveC の Category と区別するための別名
typealias LedgerCategory = KakeiboCore.Category
/// SwiftUI の Transaction と区別するための別名
typealias LedgerTransaction = KakeiboCore.Transaction

/// 画面が読むデータ（保存のたびに読み直す。DD-UI）
@MainActor
@Observable
final class LedgerData {
    var accounts: [Account] = []
    var categories: [LedgerCategory] = []
    var tags: [Tag] = []
    var transactions: [Transaction] = []
    var budgets: [Budget] = []
    var anchors: [BalanceAnchor] = []
    var rawMails: [RawMail] = []
    var loaded = false
    /// 読み直した時刻（予定の確定などの判定に使う）
    var now = Date()

    let calendar = Calendar.japan

    var env: AppEnvironment { .shared }

    func reload() async {
        guard let s = try? await env.store.snapshot(exportedAt: Date()) else { return }
        accounts = s.accounts.sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
        categories = s.categories.sorted { $0.sortOrder < $1.sortOrder }
        tags = s.tags.sorted { $0.name < $1.name }
        transactions = s.transactions
        budgets = s.budgets
        anchors = s.balanceAnchors
        rawMails = s.rawMails
        now = Date()
        loaded = true
    }

    // MARK: 参照

    var activeAccounts: [Account] { accounts.filter { !$0.isArchived } }
    var banks: [Account] { activeAccounts.filter { $0.kind == .bank } }
    var cards: [Account] { activeAccounts.filter { $0.kind == .card } }

    func account(_ id: UUID?) -> Account? {
        guard let id else { return nil }
        return accounts.first { $0.id == id }
    }

    func accountName(_ id: UUID?) -> String { account(id)?.name ?? "—" }

    func transaction(_ id: UUID) -> Transaction? { transactions.first { $0.id == id } }

    func tagNames(_ ids: [UUID]) -> [String] { ids.compactMap { id in tags.first { $0.id == id }?.name } }

    var majors: [LedgerCategory] { categories.filter(\.isMajor) }

    func minors(of major: LedgerCategory) -> [LedgerCategory] {
        categories.filter { $0.parentId == major.id }
    }

    func categoryName(_ id: UUID?) -> String { categories.pathName(of: id) }

    // MARK: 計算

    var currentMonth: YearMonth { YearMonth(date: now, calendar: calendar) }

    func transactions(in month: YearMonth) -> [Transaction] {
        let r = month.interval(in: calendar)
        return transactions.filter { $0.occurredAt >= r.start && $0.occurredAt < r.end }
            .sorted { ($0.occurredAt, $0.createdAt) > ($1.occurredAt, $1.createdAt) }
    }

    func summary(_ month: YearMonth) -> MonthSummary {
        LedgerCalculator.monthSummary(month: month, transactions: transactions, categories: categories,
                                      now: now, calendar: calendar)
    }

    func budgetStatuses(_ month: YearMonth) -> [BudgetStatus] {
        BudgetCalculator.statuses(month: month, budgets: budgets, summary: summary(month), categories: categories)
    }

    func latestAnchor(_ accountId: UUID) -> BalanceAnchor? {
        anchors.filter { $0.accountId == accountId }.max { $0.at < $1.at }
    }

    func balance(_ account: Account) -> Yen {
        BalanceCalculator.estimatedBalance(accountId: account.id, anchor: latestAnchor(account.id),
                                           transactions: transactions.filter { $0.involves(account.id) }, now: now)
    }

    func unpaid(_ card: Account) -> Yen {
        BalanceCalculator.cardUnpaid(cardId: card.id, anchor: latestAnchor(card.id),
                                     transactions: transactions.filter { $0.involves(card.id) }, now: now)
    }

    func nextDebit(_ card: Account) -> Transaction? {
        BalanceCalculator.nextDebit(cardId: card.id, transactions: transactions, now: now)
    }

    func staleProvisionals(_ card: Account) -> [Transaction] {
        let days = AppSettings.core.provisionalStaleDays
        return transactions.filter {
            $0.accountId == card.id && StatusResolver.isStaleProvisional($0, now: now, staleDays: days, calendar: calendar)
        }
    }

    var inbox: [RawMail] { rawMails.filter(\.isInInbox).sorted { $0.receivedAt > $1.receivedAt } }

    var needsInput: [Transaction] {
        transactions.filter(\.needsInput).sorted { $0.occurredAt > $1.occurredAt }
    }

    func status(_ t: Transaction) -> TransactionStatus { StatusResolver.effectiveStatus(t, now: now) }
}

// MARK: - 表示の書式

extension Int {
    /// 1280 → "1,280円"（DD-FMT-01）
    var yen: String { YenFormatter.format(self) }
}

enum Fmt {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.calendar = Calendar.japan
        f.timeZone = Calendar.japan.timeZone
        f.dateFormat = format
        return f
    }

    private static let dayF = formatter("M/d(E)")
    private static let dateTimeF = formatter("yyyy/M/d H:mm")
    private static let dateF = formatter("yyyy/M/d")
    private static let fileF = formatter("yyyyMMdd-HHmm")

    static func day(_ d: Date) -> String { dayF.string(from: d) }
    static func dateTime(_ d: Date) -> String { dateTimeF.string(from: d) }
    static func date(_ d: Date) -> String { dateF.string(from: d) }
    static func file(_ d: Date) -> String { fileF.string(from: d) }
    static func month(_ m: YearMonth) -> String { "\(m.year)年\(m.month)月" }
}
