import Foundation
import Observation
import KakeiboCore

/// ObjectiveC の Category と区別するための別名
typealias LedgerCategory = KakeiboCore.Category
/// SwiftUI の Transaction と区別するための別名
typealias LedgerTransaction = KakeiboCore.Transaction

/// 画面が読むデータ（保存のたびに読み直す。DD-DAT-02）。
/// 取引は全件ではなく、画面が使う範囲だけを読む（NFR-04）:
/// 表示中の月とその前月、口座ごとの最新の基準点より後、締め日のあるカードの直近 6 か月、予定・未済・仮、要入力
@MainActor
@Observable
final class LedgerData {
    var accounts: [Account] = []
    var categories: [LedgerCategory] = []
    var tags: [Tag] = []
    var transactions: [Transaction] = []
    var budgets: [Budget] = []
    var merchantRules: [MerchantRule] = []
    var fixedCosts: [FixedCost] = []
    var anchors: [BalanceAnchor] = []
    /// 未解析トレイのメール
    var rawMails: [RawMail] = []
    var loaded = false
    /// 読んである月（表示中の月とその前月）
    private var loadedMonths: Set<YearMonth> = []
    /// 読み直した時刻（予定の確定などの判定に使う）
    var now = Date()

    let calendar = Calendar.japan

    let env: AppEnvironment

    init(env: AppEnvironment = .shared) {
        self.env = env
    }

    func reload() async {
        let store = env.store
        let now = env.clock.now
        let current = YearMonth(date: now, calendar: calendar)
        let months = loadedMonths.union([current, current.previous])
        do {
            let accounts = try await store.accounts()
            var anchors: [BalanceAnchor] = []
            for a in accounts { anchors += try await store.anchors(accountId: a.id) }
            var queries = months.map { m -> TransactionQuery in
                let r = m.interval(in: calendar)
                return TransactionQuery(occurredFrom: r.start, occurredTo: r.end)
            }
            for a in accounts {
                let anchor = anchors.filter { $0.accountId == a.id }.max { $0.at < $1.at }
                queries.append(TransactionQuery(effectiveAfter: anchor?.at, accountIds: [a.id]))
                // 請求（BR-17）は引落月が 2 か月前の分まで見るので、その利用期間まで読む
                if a.kind == .card, a.billing != nil {
                    let from = current.adding(months: -(CardBillCalculator.lookbackMonths + 4)).start(in: calendar)
                    queries.append(TransactionQuery(occurredFrom: from, accountIds: [a.id]))
                }
            }
            queries.append(TransactionQuery(statuses: [.scheduled, .failed, .provisional]))
            queries.append(TransactionQuery(needsInput: true))
            var byId: [UUID: Transaction] = [:]
            for q in queries {
                for t in try await store.transactions(q) { byId[t.id] = t }
            }
            let categories = try await store.categories()
            let tags = try await store.tags()
            let budgets = try await store.budgets()
            let inbox = try await store.rawMails(inboxOnly: true)
            let merchantRules = try await store.merchantRules()
            let fixedCosts = try await store.fixedCosts()

            self.accounts = accounts.sorted { ($0.sortOrder, $0.name) < ($1.sortOrder, $1.name) }
            self.categories = categories.sorted { $0.sortOrder < $1.sortOrder }
            self.tags = tags.sorted { $0.name < $1.name }
            self.transactions = Array(byId.values)
            self.budgets = budgets
            self.merchantRules = merchantRules
            self.fixedCosts = fixedCosts
            self.anchors = anchors
            self.rawMails = inbox
            self.loadedMonths = months
            self.now = now
            self.loaded = true
        } catch {
            return
        }
    }

    /// 家計簿の画面で別の月を開いたとき、その月と前月を読み足す
    func ensureLoaded(_ month: YearMonth) async {
        let missing = [month, month.previous].filter { !loadedMonths.contains($0) }
        guard !missing.isEmpty else { return }
        var byId = Dictionary(transactions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for m in missing {
            let r = m.interval(in: calendar)
            guard let txs = try? await env.store.transactions(TransactionQuery(occurredFrom: r.start, occurredTo: r.end)) else { return }
            for t in txs { byId[t.id] = t }
            loadedMonths.insert(m)
        }
        transactions = Array(byId.values)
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

    /// カードの請求（BR-17）。引落月が 2 か月前の分から
    func bills(_ card: Account) -> [CardBill] {
        let from = currentMonth.adding(months: -CardBillCalculator.lookbackMonths)
        return CardBillCalculator.bills(card: card, transactions: transactions.filter { $0.involves(card.id) },
                                        now: now, calendar: calendar, from: from)
    }

    /// カードの引落予定（BR-18）
    func scheduled(_ card: Account) -> ScheduledDebit {
        CardBillCalculator.scheduled(card: card, anchor: latestAnchor(card.id),
                                     transactions: transactions.filter { $0.involves(card.id) }, now: now, calendar: calendar)
    }

    /// 使えるお金（FR-BAL-16, BR-18）
    var availableMoney: AvailableMoney {
        AvailableMoneyCalculator.compute(accounts: activeAccounts, anchors: anchors, transactions: transactions,
                                         now: now, calendar: calendar)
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
